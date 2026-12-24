import Foundation

/// Display-only Chinese game title resolver.
///
/// Priority order (never mutates files, `name.txt`, build paths, or launch logic):
/// 1. Existing display title if it already contains real Chinese characters (preserves manual Chinese renames).
/// 2. Official Simplified Chinese (`zh-Hans`, NACP slot 14) from `control.nacp`.
/// 3. Official Traditional Chinese (`zh-Hant`, NACP slot 13) from `control.nacp`.
/// 4. Curated Title ID -> official Chinese title database (no machine translation).
/// 5. Original display name verbatim.
enum ChineseGameTitleDB {
    private static let lock = NSLock()
    private static var cache: [String: String] = [:]

    /// Returns the best display name for a `ShelfItem` without modifying any underlying data.
    static func displayName(for item: ShelfItem) -> String {
        let tid = resolvedTitleID(item)
        return displayName(titleID: tid, original: item.name)
    }

    /// Returns the best display name for a Title ID and original fallback name.
    static func displayName(titleID: String?, original: String) -> String {
        let trimmed = original.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, isChineseTitle(trimmed) {
            return original
        }
        guard let tid = titleID?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
              tid.count == 16 else {
            return original
        }

        let cacheKey = "\(tid)|\(trimmed)"
        lock.lock()
        if let hit = cache[cacheKey] {
            lock.unlock()
            return hit
        }
        lock.unlock()

        let resolved = resolve(titleID: tid, original: original)

        lock.lock()
        cache[cacheKey] = resolved
        lock.unlock()
        return resolved
    }

    /// Clears cached title lookups (for example after importing or rebuilding a game).
    static func invalidateCache() {
        lock.lock()
        cache.removeAll()
        lock.unlock()
    }

    private static func resolvedTitleID(_ item: ShelfItem) -> String? {
        if let gid = item.game?.id, gid.count == 16 { return gid.uppercased() }
        if let tid = item.titleId, tid.count == 16 { return tid.uppercased() }
        return GameTitleFormatter.titleId(in: item.name)
    }

    private static func resolve(titleID tid: String, original: String) -> String {
        // 1 & 2: Official NACP metadata (Simplified Chinese first, then Traditional Chinese).
        if let nacpURL = LibraryStore.controlNacpURL(id: tid) {
            if let hans = Engine.nacpTitle(at: nacpURL.path, preferredLanguages: ["zh-Hans"]),
               isChineseTitle(hans) {
                return hans
            }
            if let hant = Engine.nacpTitle(at: nacpURL.path, preferredLanguages: ["zh-Hant"]),
               isChineseTitle(hant) {
                return hant
            }
        }

        // 3: Title ID -> official Chinese game title database (base ID match).
        if let exact = database[tid] {
            return exact
        }
        // Normalize update/DLC tail just in case (base titles end in 000).
        if tid.hasPrefix("0100") || tid.hasPrefix("0400") {
            let base = String(tid.prefix(13)) + "000"
            if let match = database[base] {
                return match
            }
        }

        // 4: Keep original name verbatim (never machine-translate).
        return original
    }

    /// True when a string contains CJK Unified Ideographs and no Japanese Kana,
    /// so Japanese-only fallback titles do not block matching the Chinese Title ID database.
    static func isChineseTitle(_ text: String) -> Bool {
        var hasCJK = false
        for scalar in text.unicodeScalars {
            let v = scalar.value
            // Reject Japanese Hiragana / Katakana fallback titles
            if (0x3040...0x309F).contains(v) || (0x30A0...0x30FF).contains(v) {
                return false
            }
            if (0x4E00...0x9FFF).contains(v) || (0x3400...0x4DBF).contains(v) {
                hasCJK = true
            }
        }
        return hasCJK
    }

    /// Verified official Chinese titles keyed by uppercase 16-hex-digit Nintendo Switch Title ID.
    /// No guesses, no duplicates, no machine-translated entries.
    private static let database: [String: String] = [
        // The Legend of Zelda
        "01007EF00011E000": "塞尔达传说：旷野之息",
        "0100F2C0115B6000": "塞尔达传说：王国之泪",
        "01006BB00C6F0000": "塞尔达传说：织梦岛",
        "01002DA013484000": "塞尔达传说：御天之剑 HD",
        "01008CF01BAAC000": "塞尔达传说：智慧的再现",
        "01002B00111A2000": "塞尔达无双：灾厄启示录",
        "0100AE0006474000": "塞尔达无双：海拉鲁全明星豪华版",

        // Super Mario & Related
        "0100000000010000": "超级马力欧：奥德赛",
        "0100152000022000": "马力欧卡丁车 8 豪华版",
        "0100EA80032EA000": "新超级马力欧兄弟 U 豪华版",
        "010015100B514000": "超级马力欧兄弟：惊奇",
        "010028600EBDA000": "超级马力欧 3D 世界 + 狂怒世界",
        "010049900F546000": "超级马力欧 3D 全明星",
        "01009B90006DC000": "超级马力欧创作家 2",
        "010036B0034E4000": "马力欧派对：超级巨星",
        "0100F3801A7AE000": "超级马力欧派对：空前盛会",
        "0100C8A01A5C4000": "超级马力欧 RPG",
        "01006B601B6A0000": "纸片马力欧：千年之门",
        "0100A3900C3E2000": "纸片马力欧：折纸国王",
        "010057D006492000": "马力欧 + 疯狂兔子：王国之战",
        "010057001614E000": "马力欧 + 疯狂兔子：星耀之愿",
        "01005C60086BE000": "路易吉洋馆 3",
        "0100237019800000": "路易吉洋馆 2 HD",
        "01008E1019B02000": "碧姬公主：表演时刻！",
        "01008F6008C5E000": "前进！奇诺比奥队长",
        "01004D300C5AE000": "耀西的手工世界",
        "01004AD014BF0000": "马力欧激战前锋：战斗联盟",
        "0100C7300C5EC000": "马力欧高尔夫：超级冲冲冲",
        "0100656006B58000": "马力欧网球 王牌",
        "010092A0172E4000": "马力欧 & 路易吉 RPG 兄弟齐航！",
        "0100D5B01B7E0000": "马力欧 vs. 大金刚",

        // First-Party Franchises
        "01006A800016E000": "任天堂明星大乱斗 特别版",
        "01003BC0000A0000": "斯普拉遁 2",
        "0100C2500FC20000": "斯普拉遁 3",
        "01006F8002326000": "集合啦！动物森友会",
        "01004D200C586000": "星之卡比：新星同盟",
        "01004D3016C66000": "星之卡比：探索发现",
        "01006B401696A000": "星之卡比 Wii 豪华版",
        "010045D009744000": "皮克敏 3 豪华版",
        "0100B7C00933A000": "皮克敏 4",
        "010093801237C000": "密特罗德：生存恐惧",
        "010012101468C000": "密特罗德：究极 复刻版",
        "010048A00A358000": "森喜刚：热带寒流",
        "010023001D294000": "森喜刚 归来 HD",
        "01009D901BC56000": "异度神剑：终极版",
        "0100E95004038000": "异度神剑 2",
        "010074F013262000": "异度神剑 3",
        "0100453019AA8000": "异度神剑 X 终极版",
        "010055D009F78000": "火焰纹章：风花雪月",
        "0100A6301214E000": "火焰纹章：结合",
        "010085A016C20000": "火焰纹章无双：风花雪月",
        "01007300020FA000": "异界锁链",
        "010076F0049A2000": "猎天使魔女 2",
        "01004A4010FEA000": "猎天使魔女 3",
        "01007960049A6000": "猎天使魔女",
        "01002FF008C24000": "健身环大冒险",
        "0100D2F00D5C0000": "Nintendo Switch 运动",
        "010098E012054000": "世界游戏大全 51",
        "010063B012DC6000": "宝可梦传说：阿尔宙斯",
        "0100ABF008968000": "宝可梦 剑",
        "01008DB008C2C000": "宝可梦 盾",
        "0100A3D008C5C000": "宝可梦 朱",
        "0100187003A36000": "精灵宝可梦 Let's Go！皮卡丘",
        "010003F003A34000": "精灵宝可梦 Let's Go！伊布",
        "0100000011D90000": "宝可梦：晶灿钻石",
        "010018E011D92000": "宝可梦：明亮珍珠",
        "0100A250097F0000": "ARMS",
        "0100F43008C44000": "瓦里奥制造：一起来！",
        "0100C1F0051B6000": "超级瓦里奥制造",

        // Major Third-Party
        "0100B04011742000": "怪物猎人：崛起",
        "0100770008DD8000": "怪物猎人 XX",
        "01005CA01580E000": "女神异闻录 5 皇家版",
        "01008A501622C000": "女神异闻录 4 黄金版",
        "0100A83017B82000": "女神异闻录 3 携带版",
        "0100B8A016A14000": "真·女神转生 V",
        "01001B501B8CE000": "真·女神转生 V 复仇",
        "01006C300E9F0000": "勇者斗恶龙 XI S",
        "010057E011D9A000": "勇者斗恶龙 III HD-2D 重制版",
        "010099A00D3F2000": "歧路旅人",
        "0100A49017C58000": "歧路旅人 II",
        "01006A50166D8000": "三角战略",
        "01004B30143D4000": "皇家骑士团：重生",
        "01008B30181D8000": "圣兽之王",
        "0100B580172C2000": "尼尔：自动人形",
        "0100C1800A9B6000": "巫师 3：狂猎 完全版",
        "01003A400C3DA000": "黑暗之魂：重制版",
        "01000A10041EA000": "上古卷轴 V：天际",
        "0100D71004694000": "我的世界",
        "0100416004C00000": "生化危机 4",
        "010045B008A08000": "生化危机 启示录 2",
        "0100D870045B6000": "暗黑破坏神 III：永恒收藏版",
        "0100726014352000": "暗黑破坏神 II：狱火重生",
        "010069401191E000": "神界：原罪 2 终极版",
        "01008B5013250000": "荒野大镖客：救赎",
        "01005D7012C34000": "双人成行",
        "010025C0131C2000": "索尼克 未知边境",
        "0100B7E01A822000": "波斯王子：失落的王冠",
        "0100B9B018E3C000": "潜水员戴夫",
        "01001A901980C000": "幻想水浒传 I&II HD 重制版",
        "010026B00E876000": "最终幻想 X/X-2 HD",
        "010040B005D7A000": "最终幻想 XII 黄道时代",
        "0100205015F38000": "核心危机 最终幻想 VII 重聚",
        "0100A3501946E000": "女神异闻录 5 战略版",
        "0100B8D00BE4E000": "鬼泣 3 特别版",
        "01006FE013472000": "文明 VI",

        // Indies & Classics
        "0100633007D48000": "空洞骑士",
        "0100535012974000": "哈迪斯",
        "01002B30028F6000": "蔚蓝",
        "0100E65002BB8000": "星露谷物语",
        "010056B00B2AE000": "茶杯头",
        "010062200D4A2000": "死亡细胞",
        "010057E00AC8A000": "奥日与黑暗森林 决定版",
        "0100C85011484000": "奥日与萤火意志",
        "010048000C886000": "杀戮尖塔",
        "010062B01525C000": "小丑牌",
        "01007A3018CE0000": "渔帆暗涌",
        "0100B1C019F40000": "吸血鬼幸存者",
        "010035700F1B8000": "极乐迪斯科 最终剪辑版",
        "01000B900D8B0000": "泰拉瑞亚",
        "010019B008D26000": "胡闹厨房 2",
        "010035F00B7A0000": "胡闹厨房 全都好吃",
        "01005A80168C0000": "死亡之门",
        "0100279019AC0000": "动物井",
        "0100E9F01A942000": "星之海",
        "0100A5B00C2BC000": "赤痕：夜之仪式",
        "0100D4400B7B6000": "渎神",
        "01001C1018AC4000": "渎神 2",
        "010085100AB0E000": "大神 绝景版",
        "0100592014B24000": "风来之国",
        "0100C830165AE000": "十三机兵防卫圈",
        "0100C4E013E60000": "逆转裁判 123 成步堂精选集",
        "0100D85016AC8000": "幽灵诡计：幻影侦探",
        "010048A00C2E6000": "无标题大鹅模拟",
        "010070D00B84C000": "小小梦魇",
        "01007B30106AA000": "小小梦魇 2",
        "01004F500D042000": "传送门：同伴合集",
        "0400486024DEC000": "塞尔达传说：时之笛",
    ]
}
