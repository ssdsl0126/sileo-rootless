import Foundation
import ObjectiveC
import Darwin

@objc private protocol CookieStorageInitializing {
    @objc(_initWithCFHTTPCookieStorage:)
    init?(storage: UnsafeRawPointer)
}

@objc private protocol HTTPStorageInitializing {
    @objc(initPersistentStoreWithURL:)
    init?(storageURL: NSURL)
}

enum SileoNetworkStorage {
    static func configure() {
        #if !TARGET_SANDBOX && !targetEnvironment(simulator) && !targetEnvironment(macCatalyst)
        // 构建参数只控制已确认的存储目录，不参与环境识别或修改全局 HOME。
        guard let prefix = Bundle.main.object(forInfoDictionaryKey: "SileoNetworkStoragePrefix") as? String,
              !prefix.isEmpty, prefix != "/" else { return }
        guard prefix.hasPrefix("/"), let bundleIdentifier = Bundle.main.bundleIdentifier else {
            NSLog("[Sileo] Invalid network storage configuration")
            return
        }
        configureMetalCache(prefix: prefix, bundleIdentifier: bundleIdentifier)
        let cookieInitializer = NSSelectorFromString("_initWithCFHTTPCookieStorage:")
        let httpInitializer = NSSelectorFromString("initPersistentStoreWithURL:")
        let sharedHTTPSelector = NSSelectorFromString("sharedPersistentStore")
        let configurationSelector = NSSelectorFromString("defaultSessionConfiguration")
        let downloadDirectorySelector = NSSelectorFromString("set_directoryForDownloadedFiles:")
        let defaultImage = UnsafeMutableRawPointer(bitPattern: -2)
        guard let createCookieAddress = dlsym(defaultImage, "CFHTTPCookieStorageCreateFromFile"),
              let releaseAddress = dlsym(defaultImage, "CFRelease"),
              let httpClass = NSClassFromString("_NSHTTPAlternativeServicesStorage"),
              let sharedCookieMethod = class_getClassMethod(HTTPCookieStorage.self, NSSelectorFromString("sharedHTTPCookieStorage")),
              let sharedHTTPMethod = class_getClassMethod(httpClass, sharedHTTPSelector),
              class_getClassMethod(URLSessionConfiguration.self, configurationSelector) != nil,
              HTTPCookieStorage.instancesRespond(to: cookieInitializer),
              httpClass.instancesRespond(to: httpInitializer),
              URLSessionConfiguration.instancesRespond(to: downloadDirectorySelector) else {
            NSLog("[Sileo] Required network storage APIs are unavailable")
            return
        }
        let library = URL(fileURLWithPath: prefix + "/var/mobile/Library", isDirectory: true)
        let cookieDirectory = library.appendingPathComponent("Cookies", isDirectory: true)
        let httpDirectory = library.appendingPathComponent("HTTPStorages", isDirectory: true).appendingPathComponent(bundleIdentifier, isDirectory: true)
        let downloadDirectory = library.appendingPathComponent("Caches/Sileo/Temporary", isDirectory: true)
        do {
            for directory in [cookieDirectory, httpDirectory, downloadDirectory] {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                        attributes: [.posixPermissions: 0o700])
            }
        } catch {
            NSLog("[Sileo] Unable to prepare network storage: %@", String(describing: error))
            return
        }

        // 使用系统原有存储实现；新建指定文件，不读取、复制或删除旧 Cookie。
        typealias CreateCookieStorage = @convention(c) (UnsafeRawPointer?, NSURL, UnsafeRawPointer?) -> UnsafeRawPointer?
        typealias ReleaseStorage = @convention(c) (UnsafeRawPointer) -> Void
        let createCookieStorage = unsafeBitCast(createCookieAddress, to: CreateCookieStorage.self)
        let releaseStorage = unsafeBitCast(releaseAddress, to: ReleaseStorage.self)
        let cookieURL = cookieDirectory.appendingPathComponent(bundleIdentifier + ".binarycookies")
        guard let cookieReference = createCookieStorage(nil, cookieURL as NSURL, nil) else {
            NSLog("[Sileo] Unable to create cookie storage")
            return
        }
        defer { releaseStorage(cookieReference) }

        // 用初始化协议声明准确的方法族，让 Swift 正确处理失败或替代对象的所有权。
        let cookieType = unsafeBitCast(HTTPCookieStorage.self as AnyClass, to: CookieStorageInitializing.Type.self)
        let httpType = unsafeBitCast(httpClass, to: HTTPStorageInitializing.Type.self)
        let httpURL = httpDirectory.appendingPathComponent("httpstorages.sqlite")
        guard let cookieStorage = cookieType.init(storage: cookieReference) as? HTTPCookieStorage,
              let httpStorage = httpType.init(storageURL: httpURL as NSURL) else {
            NSLog("[Sileo] Unable to initialize network storage")
            return
        }
        let cookieBlock: @convention(block) (AnyObject) -> HTTPCookieStorage = { _ in cookieStorage }
        let httpBlock: @convention(block) (AnyObject) -> AnyObject = { _ in httpStorage as AnyObject }
        method_setImplementation(sharedCookieMethod, imp_implementationWithBlock(cookieBlock))
        method_setImplementation(sharedHTTPMethod, imp_implementationWithBlock(httpBlock))

        // 配置网络会话的临时目录，保留系统下载任务及其完成、失败、取消处理。
        typealias CreateConfiguration = @convention(c) (AnyObject, Selector) -> Unmanaged<URLSessionConfiguration>
        typealias SetDownloadDirectory = @convention(c) (AnyObject, Selector, NSURL) -> Void
        for name in ["defaultSessionConfiguration", "sessionConfigurationForSharedSession"] {
            let selector = NSSelectorFromString(name)
            guard let method = class_getClassMethod(URLSessionConfiguration.self, selector) else { continue }
            let original = unsafeBitCast(method_getImplementation(method), to: CreateConfiguration.self)
            let block: @convention(block) (AnyObject) -> URLSessionConfiguration = { receiver in
                let configuration = original(receiver, selector).takeUnretainedValue()
                if let implementation = class_getMethodImplementation(type(of: configuration), downloadDirectorySelector) {
                    let setDirectory = unsafeBitCast(implementation, to: SetDownloadDirectory.self)
                    setDirectory(configuration, downloadDirectorySelector, downloadDirectory as NSURL)
                }
                return configuration
            }
            method_setImplementation(method, imp_implementationWithBlock(block))
        }
        #endif
    }

    private static func configureMetalCache(prefix: String, bundleIdentifier: String) {
        let defaultImage = UnsafeMutableRawPointer(bitPattern: -2)
        guard let address = dlsym(defaultImage, "MTLSetShaderCachePath") else {
            NSLog("[Sileo] Metal cache path API is unavailable")
            return
        }
        let directory = URL(fileURLWithPath: prefix + "/var/mobile/Library/Caches", isDirectory: true)
            .appendingPathComponent(bundleIdentifier, isDirectory: true)
            .appendingPathComponent("com.apple.metalfe", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
        } catch {
            NSLog("[Sileo] Unable to prepare Metal cache: %@", String(describing: error))
            return
        }
        // Metal 首次使用缓存前指定其专用目录，不改其他系统缓存或全局环境。
        typealias SetMetalCachePath = @convention(c) (NSString) -> Void
        let setPath = unsafeBitCast(address, to: SetMetalCachePath.self)
        setPath(directory.path as NSString)
    }
}
