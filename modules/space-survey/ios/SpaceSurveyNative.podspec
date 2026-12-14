Pod::Spec.new do |s|
  s.name = 'SpaceSurveyNative'
  s.version = '1.0.0'
  s.summary = 'On-device LiDAR survey and export'
  s.description = s.summary
  s.license = { :type => 'Proprietary' }
  s.author = 'Alex MacCaw'
  s.homepage = 'https://github.com/maccman/space-survey'
  s.platforms = { :ios => '26.0' }
  s.source = { :git => '' }
  s.static_framework = true
  s.dependency 'ExpoModulesCore'
  s.frameworks = 'ARKit', 'RoomPlan', 'SwiftUI', 'RealityKit', 'AVFoundation', 'CoreImage'
  s.libraries = 'z'
  s.swift_version = '5.9'
  s.source_files = '**/*.swift'
end
