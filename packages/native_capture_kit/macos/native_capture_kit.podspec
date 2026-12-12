#
# To learn more about a Podspec see http://guides.cocoapods.org/syntax/podspec.html.
# Run `pod lib lint native_capture_kit.podspec` to validate before publishing.
#
Pod::Spec.new do |s|
  s.name             = 'native_capture_kit'
  s.version          = '0.0.1'
  s.summary          = 'Native capture and lossless export for Kacha.'
  s.description      = <<-DESC
Native capture and lossless export for Kacha.
                       DESC
  s.homepage         = 'https://github.com/Z-HYu/kacha'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'Kacha' => 'https://github.com/Z-HYu/kacha' }

  s.source           = { :path => '.' }
  s.source_files = 'native_capture_kit/Sources/native_capture_kit/**/*'

  # If your plugin requires a privacy manifest, for example if it collects user
  # data, update the PrivacyInfo.xcprivacy file to describe your plugin's
  # privacy impact, and then uncomment this line. For more information,
  # see https://developer.apple.com/documentation/bundleresources/privacy_manifest_files
  # s.resource_bundles = {'native_capture_kit_privacy' => ['native_capture_kit/Sources/native_capture_kit/PrivacyInfo.xcprivacy']}

  s.dependency 'FlutterMacOS'

  s.platform = :osx, '15.0'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
  s.swift_version = '5.0'
end
