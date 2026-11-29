//
//  NewsPlaceholderCollectionViewCell.swift
//  Sileo
//
//  Created by CoolStar on 9/2/20.
//  Copyright © 2022 Sileo Team. All rights reserved.
//

import UIKit
import Evander

class NewsPlaceholderCollectionViewCell: UICollectionViewCell {

    @IBOutlet var headlineLabel: SileoLabelView?
    @IBOutlet var subtitleLabel: SileoLabelView?
    
    func configure(readFailed: Bool) {
        headlineLabel?.numberOfLines = readFailed ? 0 : 1
        headlineLabel?.lineBreakMode = readFailed ? .byWordWrapping : .byTruncatingTail
        if readFailed {
            let bundle = LanguageHelper.shared.primaryBundle ?? .main
            headlineLabel?.text = NSLocalizedString("News_Load_Failed", bundle: bundle,
                                                     value: "Could Not Load Package History", comment: "新闻读取失败标题")
            subtitleLabel?.text = NSLocalizedString("News_Tap_To_Retry", bundle: bundle,
                                                     value: "Tap to retry.", comment: "新闻页重试提示")
        } else {
            headlineLabel?.text = String(localizationKey: "No_New_Packages")
            subtitleLabel?.text = String(localizationKey: "News_Check_Later")
        }
    }
}
