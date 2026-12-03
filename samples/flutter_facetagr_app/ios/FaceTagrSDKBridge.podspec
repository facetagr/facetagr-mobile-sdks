Pod::Spec.new do |s|
  s.name = 'FaceTagrSDKBridge'
  s.version = '0.0.1'
  s.summary = 'Links the packaged FaceTagr XCFramework into the Flutter sample.'
  s.description = 'Local podspec used by the Flutter sample app to consume the packaged FaceTagr iOS distribution.'
  s.homepage = 'https://facetagr.com'
  s.license = { :type => 'Commercial' }
  s.author = { 'FaceTagr' => 'support@facetagr.com' }
  s.source = { :path => '.' }
  s.platform = :ios, '15.0'
  s.source_files = 'FaceTagrSDKWrapper.{h,m}'
  s.public_header_files = 'FaceTagrSDKWrapper.h'
  s.vendored_frameworks = '../../../distribution/ios/FaceTagrSDK.xcframework'
  s.frameworks = 'UIKit', 'AVFoundation', 'CoreMedia', 'CoreVideo', 'Accelerate', 'CoreML', 'Metal'
  s.libraries = 'c++', 'sqlite3'
  s.pod_target_xcconfig = {
    'FRAMEWORK_SEARCH_PATHS' => '$(inherited) "${PODS_ROOT}/../../../../distribution/ios/FaceTagrSDK.xcframework/ios-arm64_x86_64-simulator" "${PODS_ROOT}/../../../../distribution/ios/FaceTagrSDK.xcframework/ios-arm64"',
    'OTHER_LDFLAGS' => '$(inherited) -framework FaceTagrSDK'
  }
end
