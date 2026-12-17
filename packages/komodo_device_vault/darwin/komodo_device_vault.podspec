Pod::Spec.new do |s|
  s.name             = 'komodo_device_vault'
  s.version          = '0.1.0'
  s.summary          = 'Device-bound credential vault for Flutter apps.'
  s.description      = 'Stores app secrets in the Keychain behind the device owner\'s check.'
  s.homepage         = 'https://github.com/GLEECBTC/komodo-defi-sdk-flutter'
  s.license          = { :file => '../LICENSE' }
  s.author           = 'GLEEC'
  s.source           = { :path => '.' }
  s.source_files     = 'komodo_device_vault/Sources/komodo_device_vault/**/*.swift'
  s.ios.deployment_target = '15.0'
  s.osx.deployment_target = '12.0'
  s.ios.dependency 'Flutter'
  s.osx.dependency 'FlutterMacOS'
  s.ios.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES', 'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386' }
  s.osx.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
  s.swift_version = '5.0'
end
