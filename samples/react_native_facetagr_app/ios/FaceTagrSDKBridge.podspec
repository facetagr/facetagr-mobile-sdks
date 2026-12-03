Pod::Spec.new do |s|
  s.name = 'FaceTagrSDKBridge'
  s.version = '0.0.1'
  s.summary = 'Links the packaged FaceTagr XCFramework into the React Native sample.'
  s.description = 'Local podspec used by the React Native sample app to consume the packaged FaceTagr iOS distribution.'
  s.homepage = 'https://facetagr.com'
  s.license = { :type => 'Commercial' }
  s.author = { 'FaceTagr' => 'support@facetagr.com' }
  s.source = { :path => '.' }
  s.platform = :ios, '15.0'
  s.source_files = 'FaceTagrSDKWrapper.{h,m}'
  s.public_header_files = 'FaceTagrSDKWrapper.h'
  s.frameworks = 'UIKit', 'AVFoundation', 'CoreMedia', 'CoreVideo', 'Accelerate', 'CoreML', 'Metal'
  s.libraries = 'c++', 'sqlite3'
end
