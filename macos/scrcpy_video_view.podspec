#
# To learn more about a Podspec see http://guides.cocoapods.org/syntax/podspec.html.
# Run `pod lib lint scrcpy_video_view.podspec` to validate before publishing.
#
Pod::Spec.new do |s|
  s.name             = 'scrcpy_video_view'
  s.version          = '0.1.0'
  s.summary          = 'Low-latency scrcpy video textures for Flutter.'
  s.description      = <<-DESC
Streams scrcpy H.264 packets directly into a VideoToolbox Flutter texture.
                       DESC
  s.homepage         = 'https://github.com/balvinderz/scrcpy_video_view'
  s.license          = { :type => 'BSD-3-Clause', :file => '../LICENSE' }
  s.author           = 'Balvinder Gambhir'

  s.source           = { :path => '.' }
  s.source_files = 'Classes/**/*'

  s.resource_bundles = {
    'scrcpy_video_view_privacy' => ['Resources/PrivacyInfo.xcprivacy']
  }

  s.dependency 'FlutterMacOS'

  s.platform = :osx, '10.15'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
  s.swift_version = '5.0'
end
