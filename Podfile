# VLCKit المستقر (خط 3.7) عبر CocoaPods الرسمي من VideoLAN.
# دعم SPM الرسمي ما زال مرتبطاً بخط 4.0 التجريبي، لذا نثبّت هنا على 3.7.3 للمنصتين.
source 'https://github.com/CocoaPods/Specs.git'

use_frameworks!

target 'FluxTV-iOS' do
  platform :ios, '17.4'
  pod 'MobileVLCKit', '3.7.3'
end

target 'FluxTV-tvOS' do
  platform :tvos, '17.4'
  pod 'TVVLCKit', '3.7.3'
end

post_install do |installer|
  installer.pods_project.targets.each do |target|
    target.build_configurations.each do |config|
      config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '17.4'
      config.build_settings['TVOS_DEPLOYMENT_TARGET'] = '17.4'
      config.build_settings['CODE_SIGNING_ALLOWED'] = 'NO'
    end
  end
end
