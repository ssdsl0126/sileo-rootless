//
//  NewsViewController.swift
//  Sileo
//
//  Created by Skitty on 2/1/20.
//  Copyright © 2022 Sileo Team. All rights reserved.
//

import Foundation
import Evander

fileprivate enum NewsSection {
    case placeholder
    case news
    case packages
}

class NewsViewController: SileoViewController, UICollectionViewDataSource, UICollectionViewDelegate, UIViewControllerPreviewingDelegate {
    @IBOutlet var collectionView: UICollectionView!
    @IBOutlet var activityIndicatorView: UIActivityIndicatorView!
    
    static let reloadNotification = Notification.Name("SileoNewPageReload")
    
    var gradientView: NewsGradientBackgroundView?

    private var sections = [Int64: [Package]]()
    private var timestamps = [Int64]()
    private var reloadOnForeground = false
    private var didFailToLoad = false
    private var lastCollectionLayoutMetrics: (width: CGFloat, safeLeft: CGFloat, safeRight: CGFloat, adjLeft: CGFloat, adjRight: CGFloat) = (0, 0, 0, 0, 0)

    var dateFormatter: DateFormatter = DateFormatter()
    private var updateQueue: DispatchQueue = DispatchQueue(label: "org.coolstar.SileoStore.news-update-queue", qos: .userInitiated)
    
    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()

        _ = NewsResolver.shared
        
        self.title = String(localizationKey: "News_Page")
        
        dateFormatter.dateStyle = DateFormatter.Style.long
        dateFormatter.timeStyle = DateFormatter.Style.short
        if let locale = LanguageHelper.shared.locale {
            dateFormatter.locale = locale
        }

        collectionView.isHidden = true
        self.activityIndicatorView.startAnimating()
        if #available(iOS 26.0, *) {
            SileoGlass.configureScrollSurface(collectionView, in: self)
        }
        let flowLayout: UICollectionViewFlowLayout? = collectionView?.collectionViewLayout as? UICollectionViewFlowLayout
        flowLayout?.sectionHeadersPinToVisibleBounds = true
        
        collectionView.register(UINib(nibName: "PackageCollectionViewCell", bundle: nil),
                                forCellWithReuseIdentifier: "PackageCollectionViewCell")
        collectionView.register(UINib(nibName: "NewsPlaceholderCollectionViewCell", bundle: nil),
                                forCellWithReuseIdentifier: "NewsPlaceholderCell")
        collectionView.register(UINib(nibName: "PackageListHeader", bundle: nil),
                                forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader,
                                withReuseIdentifier: "PackageListHeader")
        collectionView.register(UINib(nibName: "NewsDateHeader", bundle: nil),
                                forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader,
                                withReuseIdentifier: "NewsDateHeader")
        collectionView.register(NewsArticlesHeader.self,
                                forCellWithReuseIdentifier: "NewsArticlesHeader")

        self.registerForPreviewing(with: self, sourceView: self.collectionView)
        
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(updateSileoColors),
                                               name: SileoThemeManager.sileoChangedThemeNotification,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(reloadData),
                                               name: NewsViewController.reloadNotification,
                                               object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(self.reloadStates(_:)), name: PackageListManager.stateChange, object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(reloadData),
                                               name: NewsResolver.ShowNews,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(reloadAfterSuspension),
                                               name: UIApplication.didBecomeActiveNotification,
                                               object: nil)

        // Scene 创建页面前，软件包缓存可能已经加载完毕，不能只依赖完成通知。
        reloadData()
    }
    
    @objc func reloadStates(_ notification: Notification) {
        let wasInstall = notification.object as? Bool ?? false
        Thread.mainBlock { [weak self] in
            guard let self = self else { return }
            let packageCells = self.collectionView?.visibleCells.compactMap { $0 as? PackageCollectionViewCell } ?? []
            if wasInstall {
                packageCells.forEach { $0.stateBadgeView?.isHidden = true }
            } else {
                packageCells.forEach { $0.refreshState() }
            }
        }
    }
    
    @objc func updateSileoColors() {
        self.statusBarStyle = .default
        if #available(iOS 26.0, *) {
            view.backgroundColor = .sileoBackgroundColor
            collectionView.backgroundColor = .clear
            collectionView.isOpaque = false
        }
    }
    
    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        updateSileoColors()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        invalidateCollectionLayoutIfMetricsChanged()
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        invalidateCollectionLayoutIfMetricsChanged()
    }

    func scrollViewDidChangeAdjustedContentInset(_ scrollView: UIScrollView) {
        invalidateCollectionLayoutIfMetricsChanged()
        TabBarController.singleton?.handleModernPadScrollDidChangeAdjustedInset(scrollView)
    }

    private func invalidateCollectionLayoutIfMetricsChanged() {
        guard let collectionView else { return }
        let metrics = (collectionView.bounds.width,
                       collectionView.safeAreaInsets.left,
                       collectionView.safeAreaInsets.right,
                       collectionView.adjustedContentInset.left,
                       collectionView.adjustedContentInset.right)
        guard abs(metrics.0 - lastCollectionLayoutMetrics.width) > 0.5 ||
              abs(metrics.1 - lastCollectionLayoutMetrics.safeLeft) > 0.5 ||
              abs(metrics.2 - lastCollectionLayoutMetrics.safeRight) > 0.5 ||
              abs(metrics.3 - lastCollectionLayoutMetrics.adjLeft) > 0.5 ||
              abs(metrics.4 - lastCollectionLayoutMetrics.adjRight) > 0.5 else {
            return
        }
        lastCollectionLayoutMetrics = metrics
        collectionView.collectionViewLayout.invalidateLayout()
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        TabBarController.singleton?.handleModernPadScrollWillBeginDragging(scrollView)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        TabBarController.singleton?.updateLiquidGlassScroll(scrollView)
        TabBarController.singleton?.handleModernPadScrollDidScroll(scrollView)
    }

    func scrollViewShouldScrollToTop(_ scrollView: UIScrollView) -> Bool {
        TabBarController.singleton?.handleModernPadScrollShouldScrollToTop(scrollView)
        return true
    }

    func scrollViewDidScrollToTop(_ scrollView: UIScrollView) {
        TabBarController.singleton?.handleModernPadScrollDidScrollToTop(scrollView)
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        TabBarController.singleton?.handleModernPadScrollDidEndDragging(scrollView, willDecelerate: decelerate)
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        TabBarController.singleton?.handleModernPadScrollDidEndDecelerating(scrollView)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)

        updateSileoColors()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        normalizeLargeTitleLayoutMargins()

        if #available(iOS 26.0, *) {
            SileoGlass.removeLegacyBlurMarker(from: self)
        } else {
            self.navigationController?.navigationBar.superview?.tag = WHITE_BLUR_TAG
        }
        if #unavailable(iOS 26.0) {
            self.navigationController?.navigationBar._hidesShadow = true
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)

        if #unavailable(iOS 26.0) {
            self.navigationController?.navigationBar._hidesShadow = false
        }
    }
    
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        
        // Mark any visible cells as seen
        let visibleIndexes = collectionView.indexPathsForVisibleItems
        for indexPath in visibleIndexes {
            if currentSection(indexPath.section) == .packages {
                markAsSeen(indexPath)
            }
        }
    }
    
    /*
    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            self.collectionView.reloadSections(IndexSet(integer: 0))
        }
    }
    */
}

extension NewsViewController { // Get Data
    @objc func reloadData() {
        DispatchQueue.main.async {
            guard UIApplication.shared.applicationState != .background else {
                self.reloadOnForeground = true
                return
            }
            self.reloadOnForeground = false
            self.collectionView.isHidden = true
            self.activityIndicatorView.startAnimating()
            self.activityIndicatorView.isHidden = false
            self.activityIndicatorView.alpha = 1.0
            self.loadNextBatch()
        }
    }
    
    @objc private func reloadAfterSuspension() {
        if reloadOnForeground { reloadData() }
    }

    private func loadNextBatch() {
        updateQueue.async {
            let packageListManager = PackageListManager.shared
            // 必须先加载软件源中的软件包，否则已有历史记录也会被解析成空列表。
            packageListManager.initWait()
            let snapshot: [PackageStub]?
            do {
                snapshot = try DatabaseManager.shared.packageStubs()
            } catch {
                NSLog("[Sileo] Could not read package history: %@", error.localizedDescription)
                DispatchQueue.main.async {
                    self.didFailToLoad = true
                    // 保留上次成功加载的分组，只在没有内容时显示重试提示。
                    if self.sections.isEmpty {
                        self.collectionView.reloadData()
                    }
                    self.activityIndicatorView.stopAnimating()
                    self.collectionView.isHidden = false
                }
                return
            }
            guard let stubs = snapshot else {
                DispatchQueue.main.async {
                    self.reloadOnForeground = true
                    if UIApplication.shared.applicationState == .active {
                        self.reloadAfterSuspension()
                    }
                }
                return
            }
            
            // Going to take advantage of those sweet contexts and dictionaries for super speedy package loads
            var packages = [Int64: ContiguousArray<Package>]()
            var packageCache: [String: [(String, Int64, Bool, String)]] = [:]
            for stub in stubs {
                if var packages = packageCache[stub.repoURL] {
                    packages.append((stub.package, stub.firstSeen ?? 0, stub.userReadDate == 1, stub.version))
                    packageCache[stub.repoURL] = packages
                } else {
                    packageCache[stub.repoURL] = [(stub.package, stub.firstSeen ?? 0, stub.userReadDate == 1, stub.version)]
                }
            }

            // Find each package and organise into a nice dictionary
            for key in packageCache.keys {
                guard let repo = RepoManager.shared.repoList.first(where: {
                    RepoManager.shared.cacheFile(named: "Packages", for: $0).lastPathComponent == key
                }) else {
                    continue
                }
                let localPackages = packageCache[key] ?? []
                for package in localPackages {
                    if let package2 = repo.getPackage(identifier: package.0, version: package.3, ignoreArch: true) {
                        package2.userRead = package.2
                        if var packages2 = packages[package.1] {
                            packages2.append(package2)
                            packages[package.1] = packages2
                        } else {
                            packages[package.1] = [package2]
                        }
                    }
                }
            }
            // Sort the packages array based on name and size
            for timestamp in packages.keys {
                let packageArray = packages[timestamp] ?? []
                let sorted = packageListManager.sortPackages(packages: Array(packageArray), search: nil)
                packages[timestamp] = ContiguousArray(sorted)
            }
            // 包括空结果在内，都统一提交快照，避免残留旧分组或漏掉占位内容。
            var master = [Int64: [Package]]()
            for timestamp in packages.keys {
                if let packages = packages[timestamp],
                      !packages.isEmpty {
                    master[timestamp] = Array(packages)
                }
            }
            DispatchQueue.main.async {
                // Set our final new dictionary
                // We do this on the main thread to avoid a mismatch somehow
                self.didFailToLoad = false
                self.sections = master
                self.timestamps = Array(master.keys).sorted { $0 > $1 }
                self.collectionView.reloadData()

                // 不让上一轮淡出动画在新一轮加载途中提前停止指示器。
                self.activityIndicatorView.stopAnimating()
                self.collectionView.isHidden = false
            }
        }
    }
    
    private func currentSection(_ section: Int) -> NewsSection {
        if NewsResolver.shared.showNews {
            switch section {
            case 0: return .news
            case 1: return .placeholder
            default: return .packages
            }
        }
        switch section {
        case 0: return .placeholder
        default: return .packages
        }
    }
}

extension NewsViewController: UICollectionViewDelegateFlowLayout { // Collection View Data Source
    
    private var newsBuffer: Int {
        NewsResolver.shared.showNews ? 2 : 1
    }
    
    func numberOfSections(in collectionView: UICollectionView) -> Int {
        timestamps.count + newsBuffer
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        switch currentSection(section) {
        case .news: return 1
        case .placeholder: return sections.isEmpty ? 1 : 0
        case .packages: return sections[timestamps[section - newsBuffer]]?.count ?? 0
        }
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        switch currentSection(indexPath.section) {
        case .news: return collectionView.dequeueReusableCell(withReuseIdentifier: "NewsArticlesHeader", for: indexPath)
        case .placeholder:
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "NewsPlaceholderCell", for: indexPath)
            (cell as? NewsPlaceholderCollectionViewCell)?.configure(readFailed: didFailToLoad)
            return cell
        case .packages:
            guard let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "PackageCollectionViewCell",
                                                                for: indexPath) as? PackageCollectionViewCell,
                  let package = sections[timestamps[indexPath.section - newsBuffer]]?[indexPath.row] else { return PackageCollectionViewCell() }
            cell.setTargetPackage(package, isUnread: !package.userRead)
            return cell
        }
    }
    
    func collectionView(_ collectionView: UICollectionView, viewForSupplementaryElementOfKind kind: String, at indexPath: IndexPath) -> UICollectionReusableView {
        if kind == UICollectionView.elementKindSectionHeader {
            let headerView = collectionView.dequeueReusableSupplementaryView(ofKind: kind,
                                                                             withReuseIdentifier: "NewsDateHeader",
                                                                             for: indexPath) as? PackageListHeader ?? PackageListHeader()
            let date = NSDate(timeIntervalSince1970: TimeInterval(timestamps[indexPath.section - newsBuffer]))
            headerView.label?.text = dateFormatter.string(from: date as Date).uppercased(with: Locale.current)
            headerView.setNeedsLayout()
            return headerView
        }
        return UICollectionReusableView()
    }
    
    func collectionView(_ collectionView: UICollectionView,
                        layout collectionViewLayout: UICollectionViewLayout,
                        insetForSectionAt section: Int) -> UIEdgeInsets {
        let base = (collectionViewLayout as? UICollectionViewFlowLayout)?.sectionInset ?? .zero
        // 仅补充 adjustedContentInset 尚未扣除的水平安全区，避免折叠/旋转过渡帧内出现双重缩进。
        let extraLeft = max(0, collectionView.safeAreaInsets.left - collectionView.adjustedContentInset.left)
        let extraRight = max(0, collectionView.safeAreaInsets.right - collectionView.adjustedContentInset.right)
        return UIEdgeInsets(top: base.top,
                            left: base.left + extraLeft,
                            bottom: base.bottom,
                            right: base.right + extraRight)
    }

    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, referenceSizeForHeaderInSection section: Int) -> CGSize {
        switch currentSection(section) {
        case .news, .placeholder: return CGSize.zero
        case .packages: return CGSize(width: collectionView.bounds.size.width, height: 54)
        }
    }

    func collectionView(_ collectionView: UICollectionView, layout: UICollectionViewLayout, sizeForItemAt indexPath: IndexPath) -> CGSize {
        let horizontalInset = max(collectionView.safeAreaInsets.left, collectionView.adjustedContentInset.left)
            + max(collectionView.safeAreaInsets.right, collectionView.adjustedContentInset.right)
        var width = max(0, collectionView.bounds.size.width - horizontalInset)
        var height: CGFloat = 73
        switch currentSection(indexPath.section) {
        case .news: height = 180
        case .placeholder: height = 300
        case .packages:
            let isWideLayout = UIDevice.current.userInterfaceIdiom == .pad
                || collectionView.bounds.width > collectionView.bounds.height
                || traitCollection.horizontalSizeClass == .regular
            if isWideLayout {
                width = min(width, 330)
            }
        }
        return CGSize(width: width, height: height)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        if currentSection(indexPath.section) == .placeholder && didFailToLoad {
            reloadData()
            return
        }
        if currentSection(indexPath.section) != .packages { return }
        let viewController = self.controller(indexPath: indexPath)
        self.navigationController?.pushViewController(viewController, animated: true)
    }

    func collectionView(_ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        let currentSection = currentSection(indexPath.section)
        if currentSection == .news {
            let headerView = cell as? NewsArticlesHeader
            if let viewController = headerView?.viewController {
                self.addChild(viewController)
                viewController.didMove(toParent: self)
            }
            return
        } else if currentSection == .packages {
            // 队列变化通知只刷新可见单元格，重新显示缓存单元格时也要同步徽标。
            (cell as? PackageCollectionViewCell)?.refreshState()
            markAsSeen(indexPath)
        }
    }

    func collectionView(_ collectionView: UICollectionView, didEndDisplaying cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        let currentSection = currentSection(indexPath.section)
        if currentSection == .news {
            let headerView = cell as? NewsArticlesHeader
            if let viewController = headerView?.viewController {
                viewController.removeFromParent()
                viewController.didMove(toParent: nil)
            }
        }
    }
    
    private func markAsSeen(_ indexPath: IndexPath) {
        guard let safe = timestamps.safe(indexPath.section - newsBuffer),
              let section = sections[safe] else { return }
        let package = section[indexPath.row]
        DatabaseManager.shared.markAsSeen(package)
        sections[timestamps[indexPath.section - newsBuffer]]?[indexPath.row].userRead = true
    }
}

extension NewsViewController { // 3D Touch
    func controller(indexPath: IndexPath) -> PackageActions {
        guard let package = sections[timestamps[indexPath.section - newsBuffer]]?[indexPath.row] else { fatalError("Something went wrong with indexxing") }
        return NativePackageViewController.viewController(for: package)
    }

    func previewingContext(_ previewingContext: UIViewControllerPreviewing, viewControllerForLocation location: CGPoint) -> UIViewController? {
        guard let indexPath = collectionView?.indexPathForItem(at: location) else { return nil }
        if currentSection(indexPath.section) != .packages { return nil }
        let packageViewController = self.controller(indexPath: indexPath)
        return packageViewController
    }

    func previewingContext(_ previewingContext: UIViewControllerPreviewing, commit viewControllerToCommit: UIViewController) {
        self.navigationController?.pushViewController(viewControllerToCommit, animated: true)
    }
}

@available(iOS 13.0, *)
extension NewsViewController {
    func collectionView(_ collectionView: UICollectionView, contextMenuConfigurationForItemAt indexPath: IndexPath, point: CGPoint) -> UIContextMenuConfiguration? {
        if currentSection(indexPath.section) != .packages { return nil }
        let packageViewController = self.controller(indexPath: indexPath)
        let menuItems = packageViewController.actions()
        
        return UIContextMenuConfiguration(identifier: nil,
                                          previewProvider: {
                                            packageViewController
                                          },
                                          actionProvider: { _ in
                                            UIMenu(title: "", options: .displayInline, children: menuItems)
                                          })
    }
    
    func collectionView(_ collectionView: UICollectionView, willPerformPreviewActionForMenuWith configuration: UIContextMenuConfiguration, animator: UIContextMenuInteractionCommitAnimating) {
        if let controller = animator.previewViewController {
            animator.addAnimations {
                self.show(controller, sender: self)
            }
        }
    }
}

extension Array {
    func safe(_ index: Int) -> Element? {
        if (self.count - 1) < index { return nil }
        return self[index]
    }
}
