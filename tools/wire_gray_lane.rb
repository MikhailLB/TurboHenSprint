#!/usr/bin/env ruby
# Adds SPM packages (AppsFlyer, Firebase) and the NotificationService (NSE)
# target to TurboHenSprint.xcodeproj. Idempotent-ish: bails out if the NSE
# target already exists.
#
#   ruby tools/wire_gray_lane.rb

require 'xcodeproj'
require 'securerandom'

PROJECT_PATH = File.expand_path('../TurboHenSprint.xcodeproj', __dir__)
project = Xcodeproj::Project.open(PROJECT_PATH)

main_target = project.targets.find { |t| t.name == 'TurboHenSprint' }
raise 'main target not found' unless main_target

if project.targets.any? { |t| t.name == 'NotificationService' }
  puts 'NotificationService target already exists — skipping.'
  exit 0
end

# ---------------------------------------------------------------------------
# 1. SPM package references
# ---------------------------------------------------------------------------

def add_remote_package(project, url, requirement)
  ref = project.new(Xcodeproj::Project::Object::XCRemoteSwiftPackageReference)
  ref.repositoryURL = url
  ref.requirement = requirement
  project.root_object.package_references << ref
  ref
end

def add_product(project, target, package_ref, product_name)
  dep = project.new(Xcodeproj::Project::Object::XCSwiftPackageProductDependency)
  dep.package = package_ref
  dep.product_name = product_name
  target.package_product_dependencies << dep

  build_file = project.new(Xcodeproj::Project::Object::PBXBuildFile)
  build_file.product_ref = dep
  target.frameworks_build_phase.files << build_file
  dep
end

appsflyer_ref = add_remote_package(
  project, 'https://github.com/AppsFlyerSDK/AppsFlyerFramework-Dynamic',
  { 'kind' => 'upToNextMajorVersion', 'minimumVersion' => '6.12.0' }
)
firebase_ref = add_remote_package(
  project, 'https://github.com/firebase/firebase-ios-sdk',
  { 'kind' => 'upToNextMajorVersion', 'minimumVersion' => '10.0.0' }
)

add_product(project, main_target, appsflyer_ref, 'AppsFlyerLib')
add_product(project, main_target, firebase_ref, 'FirebaseCore')
add_product(project, main_target, firebase_ref, 'FirebaseMessaging')

# ---------------------------------------------------------------------------
# 2. NotificationService (NSE) target
# ---------------------------------------------------------------------------

nse_group = project.new(Xcodeproj::Project::Object::PBXFileSystemSynchronizedRootGroup)
nse_group.path = 'NotificationService'
nse_group.source_tree = '<group>'
project.main_group << nse_group

nse_product = project.new(Xcodeproj::Project::Object::PBXFileReference)
nse_product.path = 'NotificationService.appex'
nse_product.source_tree = 'BUILT_PRODUCTS_DIR'
nse_product.explicit_file_type = 'wrapper.app-extension'
nse_product.include_in_index = '0'
project.products_group << nse_product

nse_target = project.new(Xcodeproj::Project::Object::PBXNativeTarget)
nse_target.name = 'NotificationService'
nse_target.product_name = 'NotificationService'
nse_target.product_type = 'com.apple.product-type.app-extension'
nse_target.product_reference = nse_product
nse_target.file_system_synchronized_groups << nse_group
project.targets << nse_target

sources_phase = project.new(Xcodeproj::Project::Object::PBXSourcesBuildPhase)
frameworks_phase = project.new(Xcodeproj::Project::Object::PBXFrameworksBuildPhase)
resources_phase = project.new(Xcodeproj::Project::Object::PBXResourcesBuildPhase)
nse_target.build_phases << sources_phase
nse_target.build_phases << frameworks_phase
nse_target.build_phases << resources_phase

add_product(project, nse_target, firebase_ref, 'FirebaseMessaging')

nse_common_settings = {
  'ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS' => 'YES',
  'CLANG_ENABLE_MODULES' => 'YES',
  'CODE_SIGN_STYLE' => 'Automatic',
  'CURRENT_PROJECT_VERSION' => '1',
  'DEVELOPMENT_TEAM' => 'ZNXQN54PKV',
  'GENERATE_INFOPLIST_FILE' => 'NO',
  'INFOPLIST_FILE' => 'NotificationService-Info.plist',
  'INFOPLIST_KEY_NSExtensionPointIdentifier' => 'com.apple.usernotifications.service',
  'IPHONEOS_DEPLOYMENT_TARGET' => '17.0',
  'LD_RUNPATH_SEARCH_PATHS' => ['$(inherited)', '@executable_path/Frameworks', '@executable_path/../../Frameworks'],
  'MARKETING_VERSION' => '1.0',
  'PRODUCT_BUNDLE_IDENTIFIER' => 'com.turbohensprint.turbohensprintgame.NotificationService',
  'PRODUCT_NAME' => '$(TARGET_NAME)',
  'SKIP_INSTALL' => 'YES',
  'SWIFT_EMIT_LOC_STRINGS' => 'YES',
  'SWIFT_VERSION' => '5.0',
  'TARGETED_DEVICE_FAMILY' => '1,2',
}

nse_config_list = project.new(Xcodeproj::Project::Object::XCConfigurationList)
%w[Debug Release].each do |name|
  config = project.new(Xcodeproj::Project::Object::XCBuildConfiguration)
  config.name = name
  config.build_settings = nse_common_settings.dup
  nse_config_list.build_configurations << config
end
nse_config_list.default_configuration_name = 'Release'
nse_target.build_configuration_list = nse_config_list

# ---------------------------------------------------------------------------
# 3. Main target: embed the extension + entitlements + depend on NSE
# ---------------------------------------------------------------------------

main_target.build_configurations.each do |config|
  config.build_settings['CODE_SIGN_ENTITLEMENTS'] = 'TurboHenSprint.entitlements'
end

proxy = project.new(Xcodeproj::Project::Object::PBXContainerItemProxy)
proxy.container_portal = project.root_object.uuid
proxy.proxy_type = '1'
proxy.remote_global_id_string = nse_target.uuid
proxy.remote_info = 'NotificationService'

dependency = project.new(Xcodeproj::Project::Object::PBXTargetDependency)
dependency.target = nse_target
dependency.target_proxy = proxy
main_target.dependencies << dependency

embed_phase = project.new(Xcodeproj::Project::Object::PBXCopyFilesBuildPhase)
embed_phase.name = 'Embed App Extensions'
embed_phase.dst_subfolder_spec = '13' # PlugIns
embed_phase.dst_path = ''
embed_build_file = project.new(Xcodeproj::Project::Object::PBXBuildFile)
embed_build_file.file_ref = nse_product
embed_build_file.settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }
embed_phase.files << embed_build_file
main_target.build_phases << embed_phase

project.save
puts 'Wired AppsFlyer + Firebase SPM packages and the NotificationService target.'
