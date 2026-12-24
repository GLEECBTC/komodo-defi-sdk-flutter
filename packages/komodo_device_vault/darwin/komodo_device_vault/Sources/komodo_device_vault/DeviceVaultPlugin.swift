#if os(iOS)
import Flutter
import UIKit
#elseif os(macOS)
import FlutterMacOS
import Cocoa
#endif

/// Registers the device vault on each engine.
public class DeviceVaultPlugin: NSObject, FlutterPlugin {
  private let vault: DeviceVault

  private init(vault: DeviceVault) {
    self.vault = vault
  }

  public static func register(with registrar: FlutterPluginRegistrar) {
    #if os(iOS)
    let messenger = registrar.messenger()
    #elseif os(macOS)
    let messenger = registrar.messenger
    #endif
    let channel = FlutterMethodChannel(name: "komodo_device_vault", binaryMessenger: messenger)
    let instance = DeviceVaultPlugin(vault: DeviceVault(channel: channel, settings: DeviceVaultSettings()))
    // The registrar keeps the delegate, and with it the vault, alive.
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    vault.handle(call, result: result)
  }

  public func detachFromEngine(for registrar: FlutterPluginRegistrar) {
    vault.detach()
  }
}
