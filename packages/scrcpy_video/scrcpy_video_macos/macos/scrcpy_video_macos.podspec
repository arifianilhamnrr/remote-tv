Pod::Spec.new do |s|
  s.name             = 'scrcpy_video_macos'
  s.version          = '0.1.0'
  s.summary          = 'macOS VideoToolbox scrcpy H.264/HEVC decoder plugin.'
  s.description      = 'Decodes scrcpy Annex-B video streams using Apple VideoToolbox into FlutterTexture.'
  s.homepage         = 'https://github.com/remotetv'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'Remote TV' => 'dev@remotetv.local' }
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.dependency 'FlutterMacOS'
  s.platform         = :osx, '12.0'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
  s.swift_version    = '5.0'
  s.frameworks       = 'VideoToolbox', 'CoreMedia', 'CoreVideo'
end
