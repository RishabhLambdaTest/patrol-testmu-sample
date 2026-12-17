#!/usr/bin/env ruby
# Adds the Patrol "RunnerUITests" UI-testing target to ios/Runner.xcodeproj,
# mirroring leancodepl/patrol packages/patrol/example. Idempotent.
#
# Equivalent to the manual Xcode steps in Patrol's iOS setup docs:
#   File > New > Target > UI Testing Bundle (Obj-C, target = Runner),
#   replace RunnerUITests.m, add "xcode_backend build" and
#   "xcode_backend embed_and_thin" Run Script phases, match deployment target.
#
# Usage:  gem install --user-install xcodeproj
#         ruby scripts/ios_add_runneruitests_target.rb [DEVELOPMENT_TEAM]
require 'xcodeproj'

root = File.expand_path('..', __dir__)
project_path = File.join(root, 'ios', 'Runner.xcodeproj')
project = Xcodeproj::Project.open(project_path)
team = ARGV[0]

runner = project.targets.find { |t| t.name == 'Runner' } or abort 'Runner target not found'
if project.targets.any? { |t| t.name == 'RunnerUITests' }
  puts 'RunnerUITests target already exists — nothing to do'
  exit 0
end

deployment = runner.build_configurations.first.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] ||
             project.build_configurations.first.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] || '13.0'
app_bundle_id = runner.build_configurations.first.build_settings['PRODUCT_BUNDLE_IDENTIFIER']

target = project.new_target(:ui_test_bundle, 'RunnerUITests', :ios, deployment, nil, :objc)
target.add_dependency(runner)

# Source file
group = project.main_group.find_subpath('RunnerUITests', true)
group.set_source_tree('<group>')
group.set_path('RunnerUITests')
file_ref = group.new_reference('RunnerUITests.m')
target.add_file_references([file_ref])

# Build settings per configuration (Debug / Release / Profile)
xcconfig = ->(name) { project.files.find { |f| File.basename(f.path.to_s) == name } }
# RunnerUITests-<Config>.xcconfig = Pods-Runner-RunnerUITests xcconfig + Generated.xcconfig
flutter_group = project.main_group.children.find { |g| g.display_name == 'Flutter' }
xcconfigs = %w[Debug Release Profile].to_h do |cfg|
  name = "RunnerUITests-#{cfg}.xcconfig"
  File.write(File.join(root, 'ios', 'Flutter', name),
             "#include? \"Pods/Target Support Files/Pods-Runner-RunnerUITests/Pods-Runner-RunnerUITests.#{cfg.downcase}.xcconfig\"\n#include \"Generated.xcconfig\"\n") unless File.exist?(File.join(root, 'ios', 'Flutter', name))
  ref = xcconfig.call(name) || flutter_group.new_reference("Flutter/#{name}").tap { |r| r.source_tree = 'SOURCE_ROOT' }
  [cfg, ref]
end

# new_target only creates Debug/Release; add Profile to match the project.
unless target.build_configurations.any? { |c| c.name == 'Profile' }
  rel = target.build_configurations.find { |c| c.name == 'Release' }
  prof = project.new(Xcodeproj::Project::Object::XCBuildConfiguration)
  prof.name = 'Profile'
  prof.build_settings = rel.build_settings.dup
  target.build_configuration_list.build_configurations << prof
end

target.build_configurations.each do |c|
  c.base_configuration_reference = xcconfigs[c.name]
  s = c.build_settings
  s['PRODUCT_BUNDLE_IDENTIFIER'] = "#{app_bundle_id}.RunnerUITests"
  s['PRODUCT_NAME'] = '$(TARGET_NAME)'
  s['TEST_TARGET_NAME'] = 'Runner'
  s['IPHONEOS_DEPLOYMENT_TARGET'] = deployment
  s['GENERATE_INFOPLIST_FILE'] = 'YES'
  s['CODE_SIGN_STYLE'] = 'Automatic'
  s['TARGETED_DEVICE_FAMILY'] = '1,2'
  s['CLANG_ENABLE_MODULES'] = 'YES'
  s['CLANG_ENABLE_OBJC_ARC'] = 'YES'
  s['ENABLE_USER_SCRIPT_SANDBOXING'] = 'NO' # xcode_backend.sh writes outside sandbox
  s['CURRENT_PROJECT_VERSION'] = '1'
  s['MARKETING_VERSION'] = '1.0'
  s['DEVELOPMENT_TEAM'] = team if team
end

# Flutter build phases: "build" before Sources, "embed_and_thin" at the end.
build_phase = project.new(Xcodeproj::Project::Object::PBXShellScriptBuildPhase)
build_phase.name = 'xcode_backend build'
build_phase.shell_path = '/bin/sh'
build_phase.shell_script = "/bin/sh \"$FLUTTER_ROOT/packages/flutter_tools/bin/xcode_backend.sh\" build\n"
build_phase.always_out_of_date = '1'
target.build_phases.insert(0, build_phase)

embed_phase = target.new_shell_script_build_phase('xcode_backend embed_and_thin')
embed_phase.shell_path = '/bin/sh'
embed_phase.shell_script = "/bin/sh \"$FLUTTER_ROOT/packages/flutter_tools/bin/xcode_backend.sh\" embed_and_thin\n"
embed_phase.always_out_of_date = '1'

project.save

# Add RunnerUITests to the Runner scheme's Testables so `xcodebuild test` finds it.
scheme_path = File.join(project_path, 'xcshareddata', 'xcschemes', 'Runner.xcscheme')
scheme = Xcodeproj::XCScheme.new(scheme_path)
unless scheme.test_action.testables.any? { |t| t.buildable_references.any? { |b| b.target_name == 'RunnerUITests' } }
  testable = Xcodeproj::XCScheme::TestAction::TestableReference.new(target)
  testable.parallelizable = false if testable.respond_to?(:parallelizable=)
  scheme.test_action.add_testable(testable)
  scheme.save_as(project_path, 'Runner', true)
end

puts "Added RunnerUITests (deployment #{deployment}, bundle #{app_bundle_id}.RunnerUITests)"
