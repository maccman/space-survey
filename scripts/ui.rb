# Run the UI suite against the installed Release app without editing the generated iOS project.
require 'tmpdir'
require 'xcodeproj'
device = ENV.fetch('SIMULATOR_UDID')
Dir.mktmpdir('SpaceSurveyTests') do |dir|
  name = 'SurveyUI'
  project = Xcodeproj::Project.new(File.join(dir, name + '.xcodeproj'))
  suite = project.new_target(:ui_test_bundle, name, :ios, '26.0')
  suite.add_file_references([project.main_group.new_file(File.expand_path('../tests/ui/SpaceTests.swift', __dir__))])
  suite.build_configurations.each do |config|
    config.build_settings.merge!({
      'PRODUCT_BUNDLE_IDENTIFIER' => 'app.reflect.spacesurvey.tests',
      'CODE_SIGNING_ALLOWED' => 'NO',
      'SWIFT_VERSION' => '5.9',
      'TARGETED_DEVICE_FAMILY' => '1',
      'GENERATE_INFOPLIST_FILE' => 'YES'
    })
  end
  project.save
  scheme = Xcodeproj::XCScheme.new
  scheme.add_build_target(suite)
  scheme.add_test_target(suite)
  scheme.save_as(project.path, name, true)
  ok = system('xcodebuild','test','-project',project.path.to_s,'-scheme',name,'-destination',"platform=iOS Simulator,id=#{device}",
               '-parallel-testing-enabled','NO','-derivedDataPath',dir+'/Derived')
  exit(1) unless ok
end
