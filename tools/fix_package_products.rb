#!/usr/bin/env ruby
# Fixes package product names discovered only after a real build attempt:
#   - AppsFlyerFramework-Dynamic's product is "AppsFlyerLib-Dynamic", not "AppsFlyerLib"
#   - firebase-ios-sdk does not vend "FirebaseCore" as a standalone product
#     (FirebaseMessaging depends on it transitively) — drop the extra dependency.
require 'xcodeproj'

PROJECT_PATH = File.expand_path('../TurboHenSprint.xcodeproj', __dir__)
project = Xcodeproj::Project.open(PROJECT_PATH)

main_target = project.targets.find { |t| t.name == 'TurboHenSprint' }

# Rename AppsFlyerLib -> AppsFlyerLib-Dynamic on every product dependency
project.root_object.package_references.each do |pkg|
  next unless pkg.is_a?(Xcodeproj::Project::Object::XCRemoteSwiftPackageReference)
end

project.objects.select { |o| o.isa == 'XCSwiftPackageProductDependency' }.each do |dep|
  dep.product_name = 'AppsFlyerLib-Dynamic' if dep.product_name == 'AppsFlyerLib'
end

# Drop the FirebaseCore product dependency + its build file from the main target
firebase_core_dep = main_target.package_product_dependencies.find { |d| d.product_name == 'FirebaseCore' }
if firebase_core_dep
  main_target.package_product_dependencies.delete(firebase_core_dep)
  build_file = main_target.frameworks_build_phase.files.find { |f| f.product_ref == firebase_core_dep }
  main_target.frameworks_build_phase.files.delete(build_file) if build_file
  firebase_core_dep.remove_from_project
end

project.save
puts 'Fixed AppsFlyerLib-Dynamic product name and removed the non-existent FirebaseCore product.'
