#include "include/scrcpy_video_linux/scrcpy_video_plugin.h"

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>

extern "C" {
#include <libavcodec/avcodec.h>
#include <libavutil/error.h>
#include <libavutil/imgutils.h>
#include <libswscale/swscale.h>
}

#include <cstring>
#include <memory>
#include <mutex>
#include <string>
#include <unordered_map>
#include <vector>

#define SCRCPY_VIDEO_PLUGIN(obj) \
  (G_TYPE_CHECK_INSTANCE_CAST((obj), scrcpy_video_plugin_get_type(), \
                              ScrcpyVideoPlugin))

// -----------------------------------------------------------------------------
// Triple-buffered FlPixelBufferTexture for tear-free RGBA delivery.
// -----------------------------------------------------------------------------

G_DECLARE_FINAL_TYPE(ScrcpyPixelTexture, scrcpy_pixel_texture, SCRCPY,
                     PIXEL_TEXTURE, FlPixelBufferTexture)

struct _ScrcpyPixelTexture {
  FlPixelBufferTexture parent_instance;
  std::mutex* lock;
  std::vector<uint8_t>* ready_buf;
  uint32_t ready_width;
  uint32_t ready_height;
  std::vector<uint8_t>* display_buf;
  uint32_t display_width;
  uint32_t display_height;
  bool has_new_frame;
  uint64_t presented_frames;
};

G_DEFINE_TYPE(ScrcpyPixelTexture, scrcpy_pixel_texture,
              fl_pixel_buffer_texture_get_type())

static gboolean scrcpy_pixel_texture_copy_pixels(
    FlPixelBufferTexture* texture, const uint8_t** buffer, uint32_t* width,
    uint32_t* height, GError** error) {
  auto* self = SCRCPY_PIXEL_TEXTURE(texture);
  if (!self->lock || !self->display_buf) {
    g_set_error_literal(error, g_quark_from_static_string("scrcpy_video"), 1,
                        "Pixel texture already finalized");
    *buffer = nullptr;
    *width = 0;
    *height = 0;
    return FALSE;
  }
  std::lock_guard<std::mutex> guard(*self->lock);
  if (self->has_new_frame) {
    self->display_buf->swap(*self->ready_buf);
    self->display_width = self->ready_width;
    self->display_height = self->ready_height;
    self->has_new_frame = false;
    self->presented_frames++;
  }
  if (self->display_buf->empty() || self->display_width == 0 ||
      self->display_height == 0) {
    g_set_error_literal(error, g_quark_from_static_string("scrcpy_video"), 2,
                        "No pixel buffer available");
    *buffer = nullptr;
    *width = 0;
    *height = 0;
    return FALSE;
  }
  *buffer = self->display_buf->data();
  *width = self->display_width;
  *height = self->display_height;
  return TRUE;
}

static void scrcpy_pixel_texture_finalize(GObject* object) {
  auto* self = SCRCPY_PIXEL_TEXTURE(object);
  delete self->lock;
  self->lock = nullptr;
  delete self->ready_buf;
  self->ready_buf = nullptr;
  delete self->display_buf;
  self->display_buf = nullptr;
  G_OBJECT_CLASS(scrcpy_pixel_texture_parent_class)->finalize(object);
}

static void scrcpy_pixel_texture_class_init(ScrcpyPixelTextureClass* klass) {
  G_OBJECT_CLASS(klass)->finalize = scrcpy_pixel_texture_finalize;
  FL_PIXEL_BUFFER_TEXTURE_CLASS(klass)->copy_pixels =
      scrcpy_pixel_texture_copy_pixels;
}

static void scrcpy_pixel_texture_init(ScrcpyPixelTexture* self) {
  self->lock = new std::mutex();
  self->ready_buf = new std::vector<uint8_t>();
  // Pre-seed a 1x1 #0B0B0E RGBA placeholder so copy_pixels never fails before
  // FFmpeg outputs frame #1 (libflutter_linux_gtk dereferences error->message
  // without a null check when copy_pixels returns FALSE).
  self->display_buf = new std::vector<uint8_t>{0x0B, 0x0B, 0x0E, 0xFF};
  self->ready_width = 0;
  self->ready_height = 0;
  self->display_width = 1;
  self->display_height = 1;
  self->has_new_frame = false;
  self->presented_frames = 0;
}

// -----------------------------------------------------------------------------
// FFmpeg Decoder Session
// -----------------------------------------------------------------------------

namespace {

class LinuxDecoderSession {
 public:
  LinuxDecoderSession(FlTextureRegistrar* registrar, const char* codec_name)
      : registrar_(FL_TEXTURE_REGISTRAR(g_object_ref(registrar))) {
    texture_ = SCRCPY_PIXEL_TEXTURE(
        g_object_new(scrcpy_pixel_texture_get_type(), nullptr));
    fl_texture_registrar_register_texture(registrar_, FL_TEXTURE(texture_));
    texture_id_ = fl_texture_get_id(FL_TEXTURE(texture_));

    AVCodecID codec_id = AV_CODEC_ID_H264;
    if (std::strcmp(codec_name, "h265") == 0) {
      codec_id = AV_CODEC_ID_HEVC;
    } else if (std::strcmp(codec_name, "av1") == 0) {
      codec_id = AV_CODEC_ID_AV1;
    }

    const AVCodec* codec = avcodec_find_decoder(codec_id);
    if (codec) {
      codec_ctx_ = avcodec_alloc_context3(codec);
      if (codec_ctx_) {
        codec_ctx_->flags |= AV_CODEC_FLAG_LOW_DELAY;
        codec_ctx_->flags2 |= AV_CODEC_FLAG2_FAST;
        codec_ctx_->thread_type = FF_THREAD_SLICE;
        if (avcodec_open2(codec_ctx_, codec, nullptr) < 0) {
          last_error_ = "avcodec_open2 failed";
          avcodec_free_context(&codec_ctx_);
        }
      } else {
        last_error_ = "avcodec_alloc_context3 failed";
      }
    } else {
      last_error_ = std::string("decoder not found: ") + codec_name;
    }
    pkt_ = av_packet_alloc();
    frame_ = av_frame_alloc();
  }

  ~LinuxDecoderSession() {
    if (texture_ && registrar_) {
      fl_texture_registrar_unregister_texture(registrar_, FL_TEXTURE(texture_));
    }
    g_clear_object(&texture_);
    g_clear_object(&registrar_);
    if (sws_ctx_) sws_freeContext(sws_ctx_);
    if (frame_) av_frame_free(&frame_);
    if (pkt_) av_packet_free(&pkt_);
    if (codec_ctx_) avcodec_free_context(&codec_ctx_);
  }

  int64_t texture_id() const { return texture_id_; }

  void Decode(const uint8_t* data, size_t size, int64_t pts_us, bool is_config,
              bool is_key_frame) {
    if (!codec_ctx_ || !pkt_ || !frame_ || !data || size == 0) return;

    if (is_config) {
      config_packets_++;
      if (config_consumed_) {
        pending_config_.clear();
        config_consumed_ = false;
      }
      pending_config_.insert(pending_config_.end(), data, data + size);
      last_config_ = pending_config_;
      need_config_prepend_ = true;
      return;
    }

    input_packets_++;
    std::vector<uint8_t> combined;
    const uint8_t* feed_ptr = data;
    size_t feed_size = size;
    const bool should_prepend =
        !last_config_.empty() &&
        (need_config_prepend_ || (decoded_frames_ == 0 && is_key_frame));
    if (should_prepend) {
      const auto& cfg =
          !pending_config_.empty() ? pending_config_ : last_config_;
      combined.reserve(cfg.size() + size);
      combined.insert(combined.end(), cfg.begin(), cfg.end());
      combined.insert(combined.end(), data, data + size);
      feed_ptr = combined.data();
      feed_size = combined.size();
    }

    av_packet_unref(pkt_);
    if (av_new_packet(pkt_, static_cast<int>(feed_size)) < 0) return;
    std::memcpy(pkt_->data, feed_ptr, feed_size);
    pkt_->pts = pts_us;
    if (is_key_frame) {
      pkt_->flags |= AV_PKT_FLAG_KEY;
    }

    const int send_ret = avcodec_send_packet(codec_ctx_, pkt_);
    if (send_ret < 0) {
      send_errors_++;
      char errbuf[128] = {};
      av_strerror(send_ret, errbuf, sizeof(errbuf));
      last_error_ = errbuf;
      if (send_errors_ <= 5) {
        g_warning(
            "scrcpy_video: avcodec_send_packet error %d (%s), size=%zu key=%d cfg=%zu",
            send_ret, errbuf, feed_size, is_key_frame ? 1 : 0,
            last_config_.size());
      }
      return;
    }

    if (should_prepend) {
      pending_config_.clear();
      config_consumed_ = true;
      need_config_prepend_ = false;
    }

    while (avcodec_receive_frame(codec_ctx_, frame_) == 0) {
      const int w = frame_->width;
      const int h = frame_->height;
      if (w <= 0 || h <= 0 || frame_->format == AV_PIX_FMT_NONE) continue;

      sws_ctx_ = sws_getCachedContext(
          sws_ctx_, w, h, static_cast<AVPixelFormat>(frame_->format), w, h,
          AV_PIX_FMT_RGBA, SWS_BILINEAR, nullptr, nullptr, nullptr);
      if (!sws_ctx_) continue;

      staging_buf_.resize(static_cast<size_t>(w) * static_cast<size_t>(h) * 4);
      uint8_t* dst_data[4] = {staging_buf_.data(), nullptr, nullptr, nullptr};
      int dst_linesize[4] = {w * 4, 0, 0, 0};

      sws_scale(sws_ctx_, frame_->data, frame_->linesize, 0, h, dst_data,
                dst_linesize);

      bool frame_non_black = false;
      for (int gy = 1; gy <= 3 && !frame_non_black; gy++) {
        const int py = (h * gy) / 4;
        for (int gx = 1; gx <= 3; gx++) {
          const int px = (w * gx) / 4;
          const size_t off = (static_cast<size_t>(py) * static_cast<size_t>(w) +
                              static_cast<size_t>(px)) * 4;
          if (off + 3 < staging_buf_.size() &&
              (staging_buf_[off] > 10 || staging_buf_[off + 1] > 10 ||
               staging_buf_[off + 2] > 10)) {
            frame_non_black = true;
            break;
          }
        }
      }
      if (frame_non_black) {
        non_black_ = true;
      }
      decoded_w_ = w;
      decoded_h_ = h;
      decoded_frames_++;
      last_error_.clear();

      {
        std::lock_guard<std::mutex> guard(*texture_->lock);
        texture_->ready_buf->swap(staging_buf_);
        texture_->ready_width = static_cast<uint32_t>(w);
        texture_->ready_height = static_cast<uint32_t>(h);
        texture_->has_new_frame = true;
      }
      fl_texture_registrar_mark_texture_frame_available(registrar_,
                                                        FL_TEXTURE(texture_));
    }
  }

  void Resize() {
    if (codec_ctx_) {
      avcodec_flush_buffers(codec_ctx_);
    }
    need_config_prepend_ = true;
  }

  FlValue* BuildStatsValue() {
    uint64_t presented = 0;
    if (texture_ && texture_->lock) {
      std::lock_guard<std::mutex> guard(*texture_->lock);
      presented = texture_->presented_frames;
    }
    FlValue* map = fl_value_new_map();
    fl_value_set_string_take(map, "inputPackets",
                             fl_value_new_int(static_cast<int64_t>(input_packets_)));
    fl_value_set_string_take(
        map, "configPackets",
        fl_value_new_int(static_cast<int64_t>(config_packets_)));
    fl_value_set_string_take(
        map, "decodedFrames",
        fl_value_new_int(static_cast<int64_t>(decoded_frames_)));
    fl_value_set_string_take(
        map, "presentedFrames",
        fl_value_new_int(static_cast<int64_t>(presented)));
    fl_value_set_string_take(
        map, "sendErrors",
        fl_value_new_int(static_cast<int64_t>(send_errors_)));
    fl_value_set_string_take(map, "decodedWidth", fl_value_new_int(decoded_w_));
    fl_value_set_string_take(map, "decodedHeight",
                             fl_value_new_int(decoded_h_));
    fl_value_set_string_take(map, "nonBlack", fl_value_new_bool(non_black_));
    fl_value_set_string_take(map, "codecReady",
                             fl_value_new_bool(codec_ctx_ != nullptr));
    fl_value_set_string_take(map, "lastError",
                             fl_value_new_string(last_error_.c_str()));
    return map;
  }

 private:
  FlTextureRegistrar* registrar_;
  ScrcpyPixelTexture* texture_ = nullptr;
  int64_t texture_id_ = 0;

  AVCodecContext* codec_ctx_ = nullptr;
  AVPacket* pkt_ = nullptr;
  AVFrame* frame_ = nullptr;
  SwsContext* sws_ctx_ = nullptr;
  std::vector<uint8_t> staging_buf_;
  std::vector<uint8_t> pending_config_;
  std::vector<uint8_t> last_config_;
  bool config_consumed_ = false;
  bool need_config_prepend_ = false;
  uint64_t input_packets_ = 0;
  uint64_t config_packets_ = 0;
  uint64_t decoded_frames_ = 0;
  uint64_t send_errors_ = 0;
  int decoded_w_ = 0;
  int decoded_h_ = 0;
  bool non_black_ = false;
  std::string last_error_;
};

}  // namespace

struct _ScrcpyVideoPlugin {
  GObject parent_instance;
  FlTextureRegistrar* registrar;
  std::unordered_map<int64_t, std::unique_ptr<LinuxDecoderSession>>* sessions;
};

G_DEFINE_TYPE(ScrcpyVideoPlugin, scrcpy_video_plugin, g_object_get_type())

static void scrcpy_video_plugin_handle_method_call(
    ScrcpyVideoPlugin* self, FlMethodCall* method_call) {
  g_autoptr(FlMethodResponse) response = nullptr;
  const gchar* method = fl_method_call_get_name(method_call);
  FlValue* args = fl_method_call_get_args(method_call);

  if (std::strcmp(method, "create") == 0) {
    FlValue* codec_val =
        (args && fl_value_get_type(args) == FL_VALUE_TYPE_MAP)
            ? fl_value_lookup_string(args, "codec")
            : nullptr;
    const char* codec_name =
        (codec_val && fl_value_get_type(codec_val) == FL_VALUE_TYPE_STRING)
            ? fl_value_get_string(codec_val)
            : "h264";
    auto session =
        std::make_unique<LinuxDecoderSession>(self->registrar, codec_name);
    const int64_t id = session->texture_id();
    (*self->sessions)[id] = std::move(session);
    g_autoptr(FlValue) result = fl_value_new_int(id);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(result));
  } else if (std::strcmp(method, "decode") == 0) {
    if (args && fl_value_get_type(args) == FL_VALUE_TYPE_MAP) {
      FlValue* id_val = fl_value_lookup_string(args, "textureId");
      FlValue* data_val = fl_value_lookup_string(args, "data");
      FlValue* pts_val = fl_value_lookup_string(args, "ptsUs");
      FlValue* cfg_val = fl_value_lookup_string(args, "isConfig");
      FlValue* key_val = fl_value_lookup_string(args, "isKeyFrame");
      if (id_val && fl_value_get_type(id_val) == FL_VALUE_TYPE_INT &&
          data_val && fl_value_get_type(data_val) == FL_VALUE_TYPE_UINT8_LIST) {
        const int64_t id = fl_value_get_int(id_val);
        auto it = self->sessions->find(id);
        if (it != self->sessions->end()) {
          const uint8_t* bytes = fl_value_get_uint8_list(data_val);
          const size_t len = fl_value_get_length(data_val);
          const int64_t pts =
              (pts_val && fl_value_get_type(pts_val) == FL_VALUE_TYPE_INT)
                  ? fl_value_get_int(pts_val)
                  : 0;
          const bool is_cfg =
              (cfg_val && fl_value_get_type(cfg_val) == FL_VALUE_TYPE_BOOL)
                  ? fl_value_get_bool(cfg_val)
                  : false;
          const bool is_key =
              (key_val && fl_value_get_type(key_val) == FL_VALUE_TYPE_BOOL)
                  ? fl_value_get_bool(key_val)
                  : false;
          it->second->Decode(bytes, len, pts, is_cfg, is_key);
        }
      }
    }
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (std::strcmp(method, "getStats") == 0) {
    g_autoptr(FlValue) stats_val = nullptr;
    if (args && fl_value_get_type(args) == FL_VALUE_TYPE_MAP) {
      FlValue* id_val = fl_value_lookup_string(args, "textureId");
      if (id_val && fl_value_get_type(id_val) == FL_VALUE_TYPE_INT) {
        auto it = self->sessions->find(fl_value_get_int(id_val));
        if (it != self->sessions->end()) {
          stats_val = it->second->BuildStatsValue();
        }
      }
    }
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(stats_val));
  } else if (std::strcmp(method, "resize") == 0) {
    FlValue* id_val = fl_value_lookup_string(args, "textureId");
    if (id_val) {
      const int64_t id = fl_value_get_int(id_val);
      auto it = self->sessions->find(id);
      if (it != self->sessions->end()) {
        it->second->Resize();
      }
    }
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (std::strcmp(method, "dispose") == 0) {
    FlValue* id_val = fl_value_lookup_string(args, "textureId");
    if (id_val) {
      self->sessions->erase(fl_value_get_int(id_val));
    }
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }

  fl_method_call_respond(method_call, response, nullptr);
}

static void method_call_cb(FlMethodChannel* channel, FlMethodCall* method_call,
                           gpointer user_data) {
  scrcpy_video_plugin_handle_method_call(SCRCPY_VIDEO_PLUGIN(user_data),
                                         method_call);
}

static void scrcpy_video_plugin_dispose(GObject* object) {
  auto* self = SCRCPY_VIDEO_PLUGIN(object);
  delete self->sessions;
  self->sessions = nullptr;
  g_clear_object(&self->registrar);
  G_OBJECT_CLASS(scrcpy_video_plugin_parent_class)->dispose(object);
}

static void scrcpy_video_plugin_class_init(ScrcpyVideoPluginClass* klass) {
  G_OBJECT_CLASS(klass)->dispose = scrcpy_video_plugin_dispose;
}

static void scrcpy_video_plugin_init(ScrcpyVideoPlugin* self) {
  self->sessions =
      new std::unordered_map<int64_t, std::unique_ptr<LinuxDecoderSession>>();
}

void scrcpy_video_plugin_register_with_registrar(FlPluginRegistrar* registrar) {
  ScrcpyVideoPlugin* plugin = SCRCPY_VIDEO_PLUGIN(
      g_object_new(scrcpy_video_plugin_get_type(), nullptr));
  plugin->registrar = FL_TEXTURE_REGISTRAR(
      g_object_ref(fl_plugin_registrar_get_texture_registrar(registrar)));

  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  g_autoptr(FlMethodChannel) channel = fl_method_channel_new(
      fl_plugin_registrar_get_messenger(registrar),
      "dev.remotetv/scrcpy_video", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(
      channel, method_call_cb, g_object_ref(plugin), g_object_unref);

  g_object_unref(plugin);
}
