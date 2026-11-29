//
//  DatabaseManager.swift
//  Sileo
//
//  Created by Andromeda on 8/17/20.
//  Copyright © 2022 Sileo Team. All rights reserved.
//
import Foundation
import SQLite
import Evander

enum DatabaseSchemaVersion: Int {
    case versionNil = 0
    case version01000 = 1
    case version01004 = 2
    case version02000 = 3
    case version02111 = 4
}

class DatabaseManager {
    
    static let shared = DatabaseManager()
    
    private let database: Connection
    private let pendingRefreshDirectory: URL
    private let refreshLock = NSLock()
    private let stateLock = NSLock()
    private var isPaused = false
    private let databaseQueue = DispatchQueue(label: "org.coolstar.SileoStore.package-database", qos: .userInitiated)
    private var pendingWrites: [() throws -> Void] = []

    private enum AccessError: Error {
        case paused
    }
    
    init() {
        let sileoURL = EvanderNetworking._cacheDirectory.appendingPathComponent("Database")
        try? FileManager.default.createDirectory(at: sileoURL,
                                                 withIntermediateDirectories: true,
                                                 attributes: [
                                                    FileAttributeKey.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication
                                                 ])
        pendingRefreshDirectory = sileoURL.appendingPathComponent("PendingRefresh", isDirectory: true)
        let databaseURL = sileoURL.appendingPathComponent("sileo.sqlite3")
        
        guard let database = try? Connection(databaseURL.path) else {
            fatalError("Database Connection failed")
        }
        self.database = database
        
        if self.schemaVersion < DatabaseSchemaVersion.version02111.rawValue { // 2.x database is not compatible with 1.x
            _ = try? database.run("DROP table Packages")
        } else if self.schemaVersion < DatabaseSchemaVersion.version02000.rawValue {
            _ = try? database.run("DROP table NewsArticle")
            _ = try? database.run("DROP table PackageStub")
        }
        self.schemaVersion = Int32(DatabaseSchemaVersion.version02111.rawValue)
        PackageStub.createTable(database: database)
    }
    
    private var schemaVersion: Int32 {
        get {
            database.userVersion ?? 0
        }
        set {
            database.userVersion = newValue
        }
    }
    
    public func serializePackages(_ packages: [Package]) -> Set<[String: String]> {
        Set(packages.map { ["package": $0.package, "version": $0.version] })
    }
    
    func recordChanges(_ packages: [Package], firstSeenAt: Date, publishIndex: () throws -> Void) throws {
        guard !packages.isEmpty else {
            try publishIndex()
            return
        }
        let stubs = packages.map { package -> PackageStub in
            var stub = PackageStub(from: package)
            stub.firstSeenDate = firstSeenAt
            return stub
        }
        let data = try JSONEncoder().encode(stubs)
        let timestamp = Int64(firstSeenAt.timeIntervalSince1970 * 1_000_000)
        let file = pendingRefreshDirectory.appendingPathComponent("\(timestamp)-\(UUID().uuidString).json")
        try refreshLock.withLock {
            // 必须先保留待入库记录，才能替换软件包索引。
            try FileManager.default.createDirectory(at: pendingRefreshDirectory, withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
            do {
                try publishIndex()
            } catch {
                try? FileManager.default.removeItem(at: file)
                throw error
            }
        }
    }

    @discardableResult
    private func commitPendingRefreshes() throws -> Bool {
        let files = try refreshLock.withLock { () throws -> [URL] in
            guard FileManager.default.fileExists(atPath: pendingRefreshDirectory.path) else { return [] }
            return try FileManager.default.contentsOfDirectory(at: pendingRefreshDirectory,
                                                               includingPropertiesForKeys: nil,
                                                               options: .skipsHiddenFiles)
                .filter { $0.pathExtension == "json" }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
        }
        for file in files {
            let stubs = try JSONDecoder().decode([PackageStub].self, from: Data(contentsOf: file))
            try insertStubs(stubs)
            // 提交后才清理待处理记录，重复导入也会按主键去重。
            try FileManager.default.removeItem(at: file)
        }
        return !files.isEmpty
    }

    func pauseForSuspension() {
        // 先禁止打开新的读写，再中断 SQLite，等正在执行的语句释放数据库锁。
        stateLock.withLock { isPaused = true }
        database.interrupt()
        databaseQueue.sync {}
    }

    func resumeAfterSuspension() {
        stateLock.withLock { isPaused = false }
        databaseQueue.async {
            self.flushWrites()
        }
    }

    private var databaseIsPaused: Bool {
        stateLock.withLock { isPaused }
    }

    private func enqueueWrite(_ work: @escaping () throws -> Void) {
        pendingWrites.append(work)
        flushWrites()
    }

    private func flushWrites() {
        while !databaseIsPaused, let work = pendingWrites.first {
            do {
                try work()
            } catch {
                // 被挂起打断的操作留在队首，回到前台后按原顺序重试。
                if databaseIsPaused { return }
            }
            pendingWrites.removeFirst()
        }
    }
    
    public func saveQueue(onCommit: @escaping (Bool) -> Void) {
        databaseQueue.sync {
            enqueueWrite { [unowned self] in
                let committed = try self.commitPendingRefreshes()
                DispatchQueue.main.async { onCommit(committed) }
            }
        }
    }
    
    public func saveStubs(stubs: [PackageStub]) {
        guard !stubs.isEmpty else { return }
        databaseQueue.sync {
            enqueueWrite { [unowned self] in
                try self.insertStubs(stubs)
            }
        }
    }

    private func insertStubs(_ stubs: [PackageStub]) throws {
        let guid = Expression<String>("guid")
        let package = Expression<String>("package")
        let version = Expression<String>("version")
        let firstSeen = Expression<Int64>("firstSeen")
        let userRead = Expression<Int64>("userRead")
        let repoURL = Expression<String>("repoURL")
        let table = Table("Packages")

        try database.transaction {
            for stub in stubs {
                if databaseIsPaused { throw AccessError.paused }
                try database.run(table.insert(or: .ignore,
                    guid <- "\(stub.package)-\(stub.version)",
                    package <- stub.package,
                    version <- stub.version,
                    firstSeen <- Int64(stub.firstSeenDate.timeIntervalSince1970),
                    userRead <- stub.userReadDate ?? 0,
                    repoURL <- stub.repoURL
                ))
            }
        }
    }
    
    func packageStubs() throws -> [PackageStub]? {
        try databaseQueue.sync {
            guard !databaseIsPaused else { return nil }
            let package = Expression<String>("package")
            let version = Expression<String>("version")
            let firstSeen = Expression<Int64>("firstSeen")
            let userRead = Expression<Int64>("userRead")
            let repoURL = Expression<String>("repoURL")
            let query = Table("Packages").select(package, version, firstSeen, userRead, repoURL)

            var stubs: [PackageStub] = []
            do {
                // 冷启动时补写中断的刷新，避免依赖下一次软件源版本变化。
                try commitPendingRefreshes()
                // 一次读取完整快照，SQLite 中断时让可抛错的迭代器退出并释放游标。
                let rows = try database.prepareRowIterator(query)
                while !databaseIsPaused, let row = try rows.failableNext() {
                    var stub = PackageStub(packageName: row[package], version: row[version], source: row[repoURL])
                    let timestamp = row[firstSeen]
                    stub.firstSeenDate = Date(timeIntervalSince1970: TimeInterval(timestamp))
                    stub.firstSeen = timestamp
                    stub.userReadDate = row[userRead]
                    stubs.append(stub)
                }
            } catch {
                if databaseIsPaused { return nil }
                throw error
            }
            return databaseIsPaused ? nil : stubs
        }
    }
    
    public func markAsSeen(_ dataPackage: Package) {
        let packageID = dataPackage.packageID
        databaseQueue.async {
            self.enqueueWrite { [unowned self] in
                let package = Expression<String>("package")
                let userRead = Expression<Int64>("userRead")
                let rows = Table("Packages").filter(package == packageID)
                try self.database.run(rows.update(userRead <- 1))
            }
        }
    }
   
    public func deleteRepo(repo: Repo) {
        let file = RepoManager.shared.cacheFile(named: "Packages", for: repo).lastPathComponent
        databaseQueue.sync {
            enqueueWrite { [unowned self] in
                try self.commitPendingRefreshes()
                let repoURL = Expression<String>("repoURL")
                let rows = Table("Packages").filter(repoURL == file)
                try self.database.run(rows.delete())
            }
        }
    }
    
}
