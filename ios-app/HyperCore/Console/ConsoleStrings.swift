import Foundation

/// Lightweight localized strings for console/gamepad UI labels so we never disturb
/// the upstream `Localization/keys.tsv` table checked by `scripts/check-l10n.sh`.
enum ConsoleStrings {
    enum Lang { case zhHans, zhHant, fr, en }

    static var currentLang: Lang {
        let code: String = {
            if let explicit = UserDefaults.standard.string(forKey: "app_lang"), !explicit.isEmpty {
                return explicit.lowercased()
            }
            if let first = Locale.preferredLanguages.first {
                return first.lowercased()
            }
            return "en"
        }()
        if code.hasPrefix("zh-hant") || code.hasPrefix("zh-tw") || code.hasPrefix("zh-hk") || code.hasPrefix("zh-mo") {
            return .zhHant
        }
        if code.hasPrefix("zh") { return .zhHans }
        if code.hasPrefix("fr") { return .fr }
        return .en
    }

    static func pick(zh: String, hant: String? = nil, fr: String, en: String) -> String {
        switch currentLang {
        case .zhHans: return zh
        case .zhHant: return hant ?? zh
        case .fr: return fr
        case .en: return en
        }
    }

    static var brandName: String { "Switch Play" }
    static var performanceDetails: String { pick(zh: "游戏详情 · 性能监控", hant: "遊戲詳情 · 效能監控", fr: "Jeu et performances", en: "Game performance") }
    static var nativeFPS: String { pick(zh: "游戏 FPS", hant: "遊戲 FPS", fr: "FPS jeu", en: "Game FPS") }
    static var outputFPS: String { pick(zh: "输出 FPS", hant: "輸出 FPS", fr: "FPS sortie", en: "Output FPS") }
    static var meanFrameTime: String { pick(zh: "平均帧间隔", hant: "平均幀間隔", fr: "Intervalle moyen", en: "Mean interval") }
    static var memoryUse: String { pick(zh: "App 内存", hant: "App 記憶體", fr: "Mémoire app", en: "App memory") }
    static var gpuMean: String { pick(zh: "GPU 平均", hant: "GPU 平均", fr: "GPU moyen", en: "GPU mean") }
    static var gpuHistory: String { pick(zh: "GPU 耗时 · 近 30 个样本", hant: "GPU 耗時 · 近 30 個樣本", fr: "Temps GPU · 30 derniers relevés", en: "GPU time · last 30 samples") }
    static var renderRequest: String { pick(zh: "渲染设置", hant: "算繪設定", fr: "Rendu demandé", en: "Requested scale") }
    static var framegenRequest: String { pick(zh: "插帧设置", hant: "補幀設定", fr: "Interpolation demandée", en: "Frame gen setting") }
    static var framegenAuto: String { pick(zh: "自动", hant: "自動", fr: "Auto", en: "Auto") }
    static var upstreamCredit: String {
        pick(
            zh: "基于开源项目 iBuilder (Absenti/iBuilder) · 保留原项目版权与许可证",
            hant: "基於開源專案 iBuilder (Absenti/iBuilder) · 保留原專案版權與授權",
            fr: "Basé sur iBuilder (Absenti/iBuilder) · Open Source",
            en: "Based on iBuilder (Absenti/iBuilder) · Open Source"
        )
    }

    // Library & Cover Flow header
    static var yourGames: String { pick(zh: "你的游戏", hant: "你的遊戲", fr: "Vos jeux", en: "Your games") }
    static func positionOf(_ index: Int, _ total: Int) -> String { "\(index) / \(total)" }
    static var emptyTitle: String { pick(zh: "库中还没有游戏", hant: "庫中還沒有遊戲", fr: "Aucun jeu dans la bibliothèque", en: "No games yet") }
    static var addGame: String { pick(zh: "添加游戏", hant: "新增遊戲", fr: "Ajouter un jeu", en: "Add game") }
    static var gameOptions: String { pick(zh: "游戏设置", hant: "遊戲設定", fr: "Réglages du jeu", en: "Game settings") }
    static var settings: String { pick(zh: "设置", hant: "設定", fr: "Réglages", en: "Settings") }
    static var build: String { pick(zh: "构建", hant: "建置", fr: "Build", en: "Build") }
    static var library: String { pick(zh: "游戏库", hant: "遊戲庫", fr: "Bibliothèque", en: "Library") }
    static var classicLayout: String { pick(zh: "经典视图", hant: "經典檢視", fr: "Vue classique", en: "Classic view") }
    static var consoleLayout: String { pick(zh: "主机封面流", hant: "主機封面流", fr: "Vue console 3D", en: "3D Cover Flow") }
    static var search: String { pick(zh: "搜索", hant: "搜尋", fr: "Rechercher", en: "Search") }
    static var quickMenu: String { pick(zh: "快捷菜单", hant: "快捷選單", fr: "Menu rapide", en: "Quick menu") }
    static var sort: String { pick(zh: "排序", hant: "排序", fr: "Trier", en: "Sort") }
    static var filter: String { pick(zh: "筛选", hant: "篩選", fr: "Filtrer", en: "Filter") }
    static var favorite: String { pick(zh: "收藏", hant: "收藏", fr: "Favori", en: "Favorite") }
    static var unfavorite: String { pick(zh: "取消收藏", hant: "取消收藏", fr: "Retirer des favoris", en: "Unfavorite") }
    static var refreshSources: String { pick(zh: "刷新来源", hant: "重新整理來源", fr: "Actualiser les sources", en: "Refresh sources") }
    static var done: String { pick(zh: "完成", hant: "完成", fr: "Terminé", en: "Done") }
    static var close: String { pick(zh: "关闭", hant: "關閉", fr: "Fermer", en: "Close") }
    static var back: String { pick(zh: "返回", hant: "返回", fr: "Retour", en: "Back") }
    static var select: String { pick(zh: "选择", hant: "選擇", fr: "Sélectionner", en: "Select") }
    static var menu: String { pick(zh: "菜单", hant: "選單", fr: "Menu", en: "Menu") }
    static var tabs: String { pick(zh: "切换页面", hant: "切換頁面", fr: "Onglets", en: "Tabs") }
    static var groups: String { pick(zh: "切换分组", hant: "切換群組", fr: "Sections", en: "Groups") }
    static var shortcuts: String { pick(zh: "设置快捷入口", hant: "設定捷徑", fr: "Accès rapide", en: "Quick settings") }
    static var focusPrimary: String { pick(zh: "定位主操作", hant: "定位主要操作", fr: "Action principale", en: "Focus action") }
    static var resetPreset: String { pick(zh: "恢复默认", hant: "恢復預設", fr: "Profil par défaut", en: "Reset to default") }
    static var globalPreset: String { pick(zh: "全局游戏预设", hant: "全域遊戲預設", fr: "Profil global des jeux", en: "Global game preset") }
    static var globalPresetNote: String { pick(zh: "下次启动游戏生效。单款游戏的预设和手动设置优先。", hant: "下次啟動遊戲生效。個別遊戲的預設與手動設定優先。", fr: "Au prochain lancement. Les profils et réglages propres à chaque jeu restent prioritaires.", en: "Applies next launch. Per-game profiles and manual settings take priority.") }
    static var followGlobal: String { pick(zh: "跟随全局", hant: "跟隨全域", fr: "Suivre le profil global", en: "Follow global") }
    static var startupWarmup: String { pick(zh: "启动预热", hant: "啟動預熱", fr: "Préchauffage au lancement", en: "Startup prewarming") }
    static var warmupFailed: String { pick(zh: "预热设置未保存，请检查存储空间。", hant: "預熱設定未儲存，請檢查儲存空間。", fr: "Préchauffage non enregistré. Vérifie l’espace libre.", en: "Could not save prewarming settings. Check free space.") }
    static func warmupTitle(_ mode: StartupWarmup) -> String {
        switch mode {
        case .follow: return pick(zh: "跟随全局", hant: "跟隨全域", fr: "Global", en: "Global")
        case .fast: return pick(zh: "快速", hant: "快速", fr: "Rapide", en: "Fast")
        case .smart: return pick(zh: "智能", hant: "智慧", fr: "Auto", en: "Smart")
        case .full: return pick(zh: "完整", hant: "完整", fr: "Complet", en: "Full")
        case .legacyEight: return "8%"
        }
    }
    static func warmupNote(_ mode: StartupWarmup) -> String {
        switch mode {
        case .follow: return followGlobal
        case .fast, .legacyEight:
            return pick(zh: "下次启动先预热 \(mode.rawValue)%，进入新场景可能卡顿。", hant: "下次啟動先預熱 \(mode.rawValue)%，進入新場景可能卡頓。", fr: "Au prochain lancement : \(mode.rawValue) %. Des saccades restent possibles dans de nouvelles scènes.", en: "Prewarm \(mode.rawValue)% next launch. New scenes may stutter.")
        case .smart:
            return pick(zh: "下次启动按清单大小自动决定预热比例。", hant: "下次啟動依清單大小自動決定預熱比例。", fr: "Au prochain lancement, la taille de la liste détermine le pourcentage.", en: "Choose the share automatically from the list size next launch.")
        case .full:
            return pick(zh: "下次启动预热已知管线的 100%，复用已有缓存。首次等待可能较长。", hant: "下次啟動預熱已知管線的 100%，沿用現有快取。首次等待可能較久。", fr: "Au prochain lancement : 100 % des pipelines connus, avec le cache existant. Le premier démarrage peut être long.", en: "Prewarm 100% of known pipelines next launch, reusing cached work. The first run may take longer.")
        }
    }
    static var warmupSearch: [String] {
        [startupWarmup, "PSO", "shader", "着色器预热", "管线预热", "预编译", "100%"] + StartupWarmup.gameOptions.map { warmupTitle($0) }
    }
    static var globalWriteFailed: String { pick(zh: "全局预设未保存，请检查存储空间。", hant: "全域預設未儲存，請檢查儲存空間。", fr: "Profil non enregistré. Vérifie l’espace disponible.", en: "Preset not saved. Check available storage.") }
    static var stableTitle: String { pick(zh: "稳定优先", hant: "穩定優先", fr: "Stabilité", en: "Stability") }
    static var lowMemoryPreset: String { pick(zh: "低内存预设", hant: "低記憶體預設", fr: "Profil mémoire réduite", en: "Low memory preset") }
    static var framegenNote: String { pick(zh: "仅适用于兼容的 NVN 游戏。游戏仍以 30 FPS 为目标，插帧可能增加操作延迟或产生重影。", hant: "僅適用於相容的 NVN 遊戲。遊戲仍以 30 FPS 為目標，補幀可能增加操作延遲或產生殘影。", fr: "Jeux NVN compatibles uniquement. Le jeu vise toujours 30 i/s. L’interpolation peut ajouter de la latence ou des images fantômes.", en: "Compatible NVN games only. The game still targets 30 FPS. Interpolation may add input lag or ghosting.") }
    static func globalTitle(_ key: String) -> String {
        switch key {
        case "quality": return pick(zh: "画质优先", hant: "畫質優先", fr: "Haute qualité", en: "High quality")
        case "performance": return pick(zh: "帧率优先", hant: "幀率優先", fr: "Fluidité 60", en: "High FPS")
        case "balanced": return pick(zh: "均衡模式", hant: "均衡模式", fr: "Équilibré", en: "Balanced")
        case "framegen_2x": return pick(zh: "插帧流畅", hant: "補幀流暢", fr: "Interpolation 2×", en: "Frame generation 2×")
        case "stable": return stableTitle
        case "performance_8gb": return pick(zh: "节能模式", hant: "節能模式", fr: "Économie", en: "Power saver")
        case "memory": return pick(zh: "低内存", hant: "低記憶體", fr: "Mémoire réduite", en: "Low memory")
        case "coolboost": return pick(zh: "节能降温 · 实验性", hant: "節能降溫 · 實驗性", fr: "Économie · expérimental", en: "CoolBoost · experimental")
        default: return pick(zh: "游戏默认", hant: "遊戲預設", fr: "Par défaut du jeu", en: "Game default")
        }
    }
    static func globalDetail(_ key: String) -> String {
        switch key {
        case "quality": return pick(zh: "原生帧率 · 100% 渲染 · 主机模式", hant: "原生幀率 · 100% 算繪 · 主機模式", fr: "Cadence native · 100 % · Dock", en: "Native FPS · 100% scale · Docked")
        case "performance": return pick(zh: "目标 60 FPS · 75% 渲染 · MetalFX", hant: "目標 60 FPS · 75% 算繪 · MetalFX", fr: "Cible 60 i/s · 75 % · MetalFX", en: "Target 60 FPS · 75% scale · MetalFX")
        case "balanced": return pick(zh: "目标 30 FPS · 75% 渲染 · MetalFX", hant: "目標 30 FPS · 75% 算繪 · MetalFX", fr: "Cible 30 i/s · 75 % · MetalFX", en: "Target 30 FPS · 75% scale · MetalFX")
        case "framegen_2x": return pick(zh: "目标 30 → 60 FPS · 75% 渲染 · 自动插帧", hant: "目標 30 → 60 FPS · 75% 算繪 · 自動補幀", fr: "Cible 30 → 60 i/s · 75 % · interpolation auto", en: "Target 30 → 60 FPS · 75% scale · auto interpolation")
        case "stable": return pick(zh: "目标 30 FPS · 保留游戏分辨率 · 不插帧", hant: "目標 30 FPS · 保留遊戲解析度 · 不補幀", fr: "Cible 30 i/s · résolution du jeu · sans interpolation", en: "Target 30 FPS · game resolution · no framegen")
        case "performance_8gb": return pick(zh: "目标 30 FPS · 59% 渲染 · 轻量纹理", hant: "目標 30 FPS · 59% 算繪 · 輕量紋理", fr: "Cible 30 i/s · 59 % · textures allégées", en: "Target 30 FPS · 59% scale · lighter textures")
        case "memory": return pick(zh: "30 FPS · 50% 渲染 · 减少纹理和显存占用", hant: "30 FPS · 50% 算繪 · 減少紋理和記憶體用量", fr: "30 i/s, rendu 50 %, textures allégées et mémoire GPU réduite.", en: "30 FPS, 50% scale, lighter textures and lower GPU memory use.")
        case "coolboost": return pick(zh: "30 FPS · 50% 渲染 · 不插帧 · 减少预取和震动", hant: "30 FPS · 50% 算繪 · 不補幀 · 減少預取和震動", fr: "30 i/s, rendu 50 %, sans interpolation, moins de préchargement et de vibrations.", en: "30 FPS, 50% scale, no frame generation, less prefetching and vibration.")
        default: return pick(zh: "沿用各游戏的默认设置，不额外套用全局参数", hant: "沿用各遊戲的預設設定，不額外套用全域參數", fr: "Conserver les réglages par défaut de chaque jeu.", en: "Keep each game's defaults without additional global overrides.")
        }
    }
    static var saveBeforeQuit: String { pick(zh: "退出不会替你存档。请先在游戏内保存，否则可能丢失进度。", hant: "離開不會自動存檔。請先在遊戲內儲存，否則可能遺失進度。", fr: "Quitter ne garantit pas une sauvegarde. Enregistre d’abord dans le jeu.", en: "Quitting does not guarantee a save. Save in the game first or you may lose progress.") }
    static var noSaveWarning: String { pick(zh: "未在本地存档目录中发现内容。退出可能丢失全部进度，请先在游戏内保存。", hant: "本機存檔目錄中未發現內容。離開可能遺失全部進度，請先在遊戲內儲存。", fr: "Aucune donnée dans le dossier des sauvegardes locales. Enregistre dans le jeu avant de quitter pour ne pas perdre ta progression.", en: "No data found in the local save folders. Save in the game before quitting or you may lose all progress.") }
    static var waitingForExit: String { pick(zh: "正在等待游戏退出，请勿强制关闭…", hant: "正在等待遊戲結束，請勿強制關閉…", fr: "Fermeture en cours, ne force pas l’arrêt…", en: "Waiting for the game to close. Don’t force quit…") }
    static var confirmPreset: String { pick(zh: "再次按下，恢复默认预设", hant: "再按一次，恢復預設設定", fr: "Confirmer le profil par défaut", en: "Press again to reset this profile") }
    static var presetRestored: String { pick(zh: "已恢复此游戏的默认运行预设，下次启动生效。", hant: "已恢復此遊戲的預設設定，下次啟動生效。", fr: "Profil par défaut rétabli pour le prochain lancement.", en: "Default profile restored for next launch.") }
    static var presetFailure: String { pick(zh: "无法保存此游戏的运行设置，请检查可用空间。", hant: "無法儲存此遊戲的設定，請檢查可用空間。", fr: "Enregistrement impossible. Vérifie l’espace libre.", en: "Could not save game settings. Check available storage.") }
    static var details: String { pick(zh: "详情", hant: "詳情", fr: "Détails", en: "Details") }
    static var move: String { pick(zh: "移动焦点", hant: "移動焦點", fr: "Déplacer", en: "Move") }

    // Game states & actions
    static var readyToPlay: String { pick(zh: "可游玩", hant: "可遊玩", fr: "Prêt à jouer", en: "Ready to play") }
    static var needsBuild: String { pick(zh: "待构建", hant: "待建置", fr: "À construire", en: "Needs build") }
    static var needsRebuild: String { pick(zh: "需重建", hant: "需重建", fr: "À reconstruire", en: "Rebuild needed") }
    static var building: String { pick(zh: "构建中", hant: "建置中", fr: "Build en cours", en: "Building") }
    static var paused: String { pick(zh: "已暂停", hant: "已暫停", fr: "En pause", en: "Paused") }
    static var cloudOnly: String { pick(zh: "在云端", hant: "在雲端", fr: "Dans le cloud", en: "In cloud") }
    static var downloading: String { pick(zh: "下载中", hant: "下載中", fr: "Téléchargement", en: "Downloading") }
    static var play: String { pick(zh: "开始游玩", hant: "開始遊玩", fr: "Jouer", en: "Play") }
    static var buildNow: String { pick(zh: "开始构建", hant: "開始建置", fr: "Build", en: "Build") }
    static var queueBuild: String { pick(zh: "加入队列", hant: "加入佇列", fr: "File", en: "Queue") }
    static var resume: String { pick(zh: "继续", hant: "繼續", fr: "Reprendre", en: "Resume") }
    static var download: String { pick(zh: "下载", hant: "下載", fr: "Télécharger", en: "Download") }
    static var pause: String { pick(zh: "暂停", hant: "暫停", fr: "Pause", en: "Pause") }
    static var cancel: String { pick(zh: "取消", hant: "取消", fr: "Annuler", en: "Cancel") }
    static var viewBuild: String { pick(zh: "查看进度", hant: "檢視進度", fr: "Voir le build", en: "View build") }

    // Filters
    static var filterAll: String { pick(zh: "全部", hant: "全部", fr: "Tous", en: "All") }
    static var filterReady: String { pick(zh: "已就绪", hant: "已就緒", fr: "Prêts", en: "Ready") }
    static var filterSwitch2: String { pick(zh: "Switch 2", hant: "Switch 2", fr: "Switch 2", en: "Switch 2") }
    static var filterUnbuilt: String { pick(zh: "待构建", hant: "待建置", fr: "À construire", en: "To build") }

    // Sort
    static var sortRecent: String { pick(zh: "最近游玩", hant: "最近遊玩", fr: "Récents", en: "Recent") }
    static var sortName: String { pick(zh: "名称", hant: "名稱", fr: "Nom", en: "Name") }
    static var sortSize: String { pick(zh: "大小", hant: "大小", fr: "Taille", en: "Size") }
    static var sortReady: String { pick(zh: "状态", hant: "狀態", fr: "Prêts d'abord", en: "Ready first") }

    // Controllers panel & button test
    static var controllers: String { pick(zh: "手柄", hant: "手把", fr: "Manettes", en: "Controllers") }
    static var noControllersTitle: String { pick(zh: "未连接手柄", hant: "未連接手把", fr: "Aucune manette connectée", en: "No controllers connected") }
    static var noControllersNote: String {
        pick(
            zh: "在系统蓝牙设置中配对 Xbox、PlayStation 或 Switch 手柄后即可即插即用。随时也可直接使用触控或键鼠操作。",
            hant: "在系統藍牙設定中配對 Xbox、PlayStation 或 Switch 手把後即可隨插即用。隨時也可直接使用觸控或鍵鼠操作。",
            fr: "Connectez une manette Xbox, PlayStation ou Switch en Bluetooth. Le tactile et le clavier restent toujours disponibles.",
            en: "Pair an Xbox, PlayStation, or Switch controller in Bluetooth settings. Touch and keyboard are always available."
        )
    }
    static var noBattery: String { pick(zh: "无电量信息", hant: "無電量資訊", fr: "Batterie inconnue", en: "No battery level") }
    static var charging: String { pick(zh: "充电中", hant: "充電中", fr: "En charge", en: "Charging") }
    static var onAController: String { pick(zh: "手柄按键指南", hant: "手把按鍵指南", fr: "Sur une manette", en: "On a controller") }
    static var buttonsSection: String { pick(zh: "检测与映射", hant: "檢測與映射", fr: "Boutons", en: "Buttons") }
    static var buttonTest: String { pick(zh: "按键测试仪", hant: "按鍵測試儀", fr: "Test des boutons", en: "Button test") }
    static var buttonTestNote: String {
        pick(
            zh: "实时查看每个按键、摇杆和扳机的响应状态。",
            hant: "即時檢視每個按鍵、搖桿與扳機的響應狀態。",
            fr: "Visualisez en direct chaque bouton, stick et gâchette.",
            en: "See each button, stick, and trigger light up as you press it."
        )
    }
    static var buttonTestHoldHint: String {
        pick(zh: "长按返回键或轻点关闭退出测试", hant: "長按返回鍵或輕點關閉退出測試", fr: "Maintenez Retour ou touchez Fermer", en: "Hold Back or tap Close to exit")
    }
    static var remapHint: String {
        pick(
            zh: "如需为单个游戏修改键位或触控布局，请打开该游戏的「详情 › 按键」。",
            hant: "如需為單個遊戲修改鍵位或觸控佈局，請開啟該遊戲的「詳情 › 按鍵」。",
            fr: "Pour remapper un jeu, ouvrez sa fiche › Commandes.",
            en: "To remap buttons per game, open Game settings › Controls."
        )
    }
    static var connectedLabel: String { pick(zh: "已连接", hant: "已連接", fr: "connectée", en: "connected") }
    static var playerPrefix: String { pick(zh: "玩家", hant: "玩家", fr: "Joueur", en: "Player") }
    static var familyXbox: String { "Xbox" }
    static var familyPlayStation: String { "PlayStation" }
    static var familyNintendo: String { "Nintendo Switch" }
    static var familyGeneric: String { pick(zh: "通用手柄", hant: "通用手把", fr: "Manette standard", en: "Controller") }
    static var leftStick: String { pick(zh: "左摇杆", hant: "左搖桿", fr: "Stick G", en: "Left stick") }
    static var rightStick: String { pick(zh: "右摇杆", hant: "右搖桿", fr: "Stick D", en: "Right stick") }
    static var leftTrigger: String { "LT / ZL" }
    static var rightTrigger: String { "RT / ZR" }
    static var padHaptics: String { pick(zh: "手柄菜单震动", hant: "手把選單震動", fr: "Vibrations du menu", en: "Controller menu haptics") }
    static var padHapticsNote: String {
        pick(
            zh: "连接 Xbox、PlayStation 等支持震动的手柄时，切换焦点与确认操作提供轻微触觉反馈。",
            hant: "連接 Xbox、PlayStation 等支援震動的手把時，切換焦點與確認操作提供輕微觸覺回饋。",
            fr: "Retours haptiques subtils sur les manettes compatibles (Xbox, DualSense…) lors de la navigation.",
            en: "Subtle haptic pulses on supported controllers (Xbox, DualSense) while navigating menus."
        )
    }
    static var scroll: String { pick(zh: "滚动页面", hant: "捲動頁面", fr: "Défiler", en: "Scroll") }
    static var overlayHintNav: String { pick(zh: "选择项", hant: "選擇項目", fr: "Naviguer", en: "Navigate") }
    static var overlayHintToggle: String { pick(zh: "切换 / 确认", hant: "切換 / 確認", fr: "Modifier", en: "Adjust") }
    static var overlayHintTab: String { pick(zh: "切换分区", hant: "切換分區", fr: "Onglet", en: "Tab") }
    static var gameLanguage: String { pick(zh: "游戏语言", hant: "遊戲語言", fr: "Langue du jeu", en: "Game language") }
    static var searchSettings: String { pick(zh: "搜索设置", hant: "搜尋設定", fr: "Rechercher un réglage", en: "Search settings") }
    static var deviceAndKeys: String { pick(zh: "密钥、证书与设备", hant: "金鑰、憑證與裝置", fr: "Clés, certificat et appareil", en: "Keys, certificate & device") }
    static var collapseSection: String { pick(zh: "已展开", hant: "已展開", fr: "Déplié", en: "Expanded") }
    static var expandSection: String { pick(zh: "已收起", hant: "已收合", fr: "Replié", en: "Collapsed") }
    static var preferences: String { pick(zh: "界面与手柄", hant: "介面與手把", fr: "Interface et manettes", en: "Interface & controllers") }
    static var morePreferences: String { pick(zh: "更多界面与行为", hant: "更多介面與行為", fr: "Plus d'options d'interface", en: "More interface options") }
    static var preferencesHint: String { pick(zh: "语言、震动、游戏内显示与退出方式", hant: "語言、震動、遊戲內顯示與離開方式", fr: "Langue, vibrations, HUD et sortie du jeu", en: "Language, haptics, HUD and quitting games") }
    static var shaderSettings: String { pick(zh: "着色器与缓存", hant: "著色器與快取", fr: "Shaders et cache", en: "Shaders & cache") }
    static var shaderSettingsHint: String { pick(zh: "AIR 编译、后台准备与缓存策略", hant: "AIR 編譯、背景準備與快取策略", fr: "Compilateur AIR, préparation et gestion du cache", en: "AIR compiler, background prep and cache policy") }
    static var advancedBuild: String { pick(zh: "高级构建选项", hant: "進階建置選項", fr: "Options avancées du build", en: "Advanced build options") }
    static var buildHint: String { pick(zh: "温控、镜像源、推荐设置与实验功能", hant: "溫控、鏡像來源、建議設定與實驗功能", fr: "Thermique, miroir, recommandations et essais", en: "Thermal controls, mirror, recommendations and experiments") }
    static var experimentsEnabled: String { pick(zh: "实验功能已开启", hant: "實驗功能已開啟", fr: "Options expérimentales actives", en: "Experimental options enabled") }
    static var sourcesAndSync: String { pick(zh: "来源与同步", hant: "來源與同步", fr: "Sources et synchronisation", en: "Sources & sync") }
    static var sourceManager: String { pick(zh: "管理游戏来源", hant: "管理遊戲來源", fr: "Gérer les sources", en: "Manage game sources") }
    static var logTools: String { pick(zh: "日志与诊断", hant: "記錄與診斷", fr: "Journaux et diagnostic", en: "Logs & diagnostics") }
    static var logToolsHint: String { pick(zh: "查看、分享、发送日志与引擎实验室", hant: "檢視、分享、傳送記錄與引擎實驗室", fr: "Consulter, partager les journaux et labo moteur", en: "View, share, send logs and engine lab") }
    static var moreTools: String { pick(zh: "高级工具", hant: "進階工具", fr: "Outils avancés", en: "Advanced tools") }
    static var toolsHint: String { pick(zh: "存档、引擎、签名与系统文件", hant: "存檔、引擎、簽署與系統檔案", fr: "Sauvegardes, moteur, signature et fichiers système", en: "Saves, engine, signing and system files") }
    static var onlineTools: String { pick(zh: "在线配置与引擎", hant: "線上設定與引擎", fr: "Profils et moteur", en: "Profiles & engine") }
    static var onlineHint: String { pick(zh: "GitHub 令牌、配置包与引擎更新", hant: "GitHub 權杖、設定套件與引擎更新", fr: "Jeton GitHub, packs de profils et mises à jour du moteur", en: "GitHub token, profile packs and engine updates") }
    static var storageTools: String { pick(zh: "存储与存档", hant: "儲存空間與存檔", fr: "Stockage et sauvegardes", en: "Storage & saves") }
    static var storageHint: String { pick(zh: "空间优化、备份、恢复与导出", hant: "空間最佳化、備份、回復與匯出", fr: "Optimisation, copies, restauration et export", en: "Cleanup, backups, restore and export") }
    static var signingTools: String { pick(zh: "签名与导出", hant: "簽署與匯出", fr: "Signature et export", en: "Signing & export") }
    static var signingHint: String { pick(zh: "证书导入、权限与 IPA 签名", hant: "憑證匯入、權限與 IPA 簽署", fr: "Certificats, droits et signature IPA", en: "Certificates, entitlements and IPA signing") }
    static var systemTools: String { pick(zh: "系统文件与同步", hant: "系統檔案與同步", fr: "Fichiers système et synchronisation", en: "System files & sync") }
    static var systemHint: String { pick(zh: "游戏目录、Mii、系统数据与 iCloud", hant: "遊戲目錄、Mii、系統資料與 iCloud", fr: "Games, Mii, données système et iCloud", en: "Games folder, Mii, system data and iCloud") }
    static var technicalTools: String { pick(zh: "技术信息与诊断", hant: "技術資訊與診斷", fr: "Informations techniques et diagnostic", en: "Technical details & diagnostics") }
    static var technicalHint: String { pick(zh: "设备信息、MetalFX、验证与原始日志", hant: "裝置資訊、MetalFX、驗證與原始記錄", fr: "Appareil, MetalFX, vérifications et journaux bruts", en: "Device details, MetalFX, validation and raw logs") }
    static var appAndCore: String { pick(zh: "应用与内核", hant: "應用與核心", fr: "Application et noyau", en: "App & core") }
    static var nszCompressTitle: String { pick(zh: "压缩为分块 NSZ", hant: "壓縮為分塊 NSZ", fr: "Compresser en NSZ par blocs", en: "Compress to block NSZ") }
    static var nszCompressDesc: String {
        pick(
            zh: "将 .nsp / .xci 压为 256 KiB 对齐分块 .nsz（匹配 DirectArchive 块大小）。已构建游戏会自动重绑，无需重建或重编着色器；节省不足 5% 时自动取消。",
            hant: "將 .nsp / .xci 壓為 256 KiB 對齊分塊 .nsz（匹配 DirectArchive 區塊大小）。已建置遊戲會自動重綁，無需重建或重編著色器；節省不足 5% 時自動取消。",
            fr: "Compresse le .nsp / .xci en .nsz par blocs de 256 Kio (aligné sur DirectArchive). Les jeux déjà construits sont reliés automatiquement sans recompiler les shaders ; annulé si le gain est inférieur à 5 %.",
            en: "Compresses .nsp / .xci into 256 KiB-aligned block .nsz (matching DirectArchive). Built games rebind automatically without rebuilding shaders; skipped if savings are under 5%."
        )
    }
    static var nszCompressButton: String { pick(zh: "压缩为分块 NSZ", hant: "壓縮為分塊 NSZ", fr: "Compresser en .nsz", en: "Compress to .nsz") }
    static var nszCompressConfirm: String { pick(zh: "压缩这个游戏文件？", hant: "壓縮這個遊戲檔案？", fr: "Compresser ce fichier de jeu ?", en: "Compress this game file?") }
    static var nszCompressConfirmMsg: String {
        pick(
            zh: "压缩期间会临时占用同等可用空间，校验并自动重绑 DirectArchive 后才会删除原文件。请保持屏幕常亮并等待完成。",
            hant: "壓縮期間會暫時佔用同等可用空間，驗證並自動重綁 DirectArchive 後才會刪除原檔案。請保持螢幕常亮並等待完成。",
            fr: "L'opération nécessite temporairement autant d'espace libre. Le fichier d'origine n'est supprimé qu'après vérification complète et mise à jour de DirectArchive.",
            en: "Requires temporary free space equal to the source file. The original file is removed only after full verification and DirectArchive rebinding."
        )
    }
    static var nszCompressing: String { pick(zh: "正在压缩并校验…", hant: "正在壓縮並驗證…", fr: "Compression et vérification…", en: "Compressing & verifying…") }
    static var nszCompressCancel: String { pick(zh: "取消", hant: "取消", fr: "Annuler", en: "Cancel") }
    static var nszCompressCancelled: String { pick(zh: "已取消压缩，原文件未改动。", hant: "已取消壓縮，原檔案未更動。", fr: "Compression annulée, fichier d'origine conservé.", en: "Compression cancelled; original file kept.") }
    static var nszCompressSkipped: String { pick(zh: "该游戏内部已高度压缩（节省不足 5%），已保留原文件。", hant: "該遊戲內部已高度壓縮（節省不足 5%），已保留原檔案。", fr: "Gain inférieur à 5 % (jeu déjà très compressé) : fichier d'origine conservé.", en: "Savings under 5% (already highly compressed); original file kept.") }
    static var nszCompressNothing: String { pick(zh: "该文件无可压缩的常规游戏分段（如增量更新或仅元数据），已保留原文件。", hant: "該檔案無可壓縮的常規遊戲分段（如增量更新或僅中繼資料），已保留原檔案。", fr: "Aucune section compressible dans ce fichier (mise à jour delta ou métadonnées) : fichier d'origine conservé.", en: "No compressible standard NCA sections in this file (e.g. delta update); original file kept.") }
    static var nszCompressNeedKeys: String { pick(zh: "需要先导入 prod.keys 才能压缩游戏文件。", hant: "需要先匯入 prod.keys 才能壓縮遊戲檔案。", fr: "Importe prod.keys avant de compresser ce jeu.", en: "Import prod.keys before compressing this game.") }
    static var nszCompressBusy: String { pick(zh: "构建、游玩或着色器准备进行中，请稍后再压缩。", hant: "建置、遊玩或著色器準備進行中，請稍後再壓縮。", fr: "Un build, un jeu ou une préparation est en cours.", en: "Busy with a build, game or shader prep.") }
    static func nszCompressDone(saved: String, before: String, after: String, rebound: Int) -> String {
        let suffix = rebound > 0
            ? pick(zh: "（已自动重绑，可直接游玩）", hant: "（已自動重綁，可直接遊玩）", fr: " (relié automatiquement, prêt à jouer)", en: " (rebound automatically, ready to play)")
            : ""
        return pick(
            zh: "已压缩：\(before) → \(after)，节省 \(saved)\(suffix)",
            hant: "已壓縮：\(before) → \(after)，節省 \(saved)\(suffix)",
            fr: "Compressé : \(before) → \(after), \(saved) libérés\(suffix)",
            en: "Compressed: \(before) → \(after), saved \(saved)\(suffix)"
        )
    }
    static var shaderCacheCapTitle: String { pick(zh: "翻译缓存上限", hant: "翻譯快取上限", fr: "Limite du cache de traduction", en: "Translation cache limit") }
    static var shaderCacheCapHint: String {
        pick(
            zh: "限制公共着色器翻译缓存（shadercache/）占用的最大空间；超出时自动按最近最少使用裁剪，不影响已构建游戏直接运行。",
            hant: "限制公共著色器翻譯快取（shadercache/）佔用的最大空間；超出時自動按最近最少使用裁剪，不影響已建置遊戲直接執行。",
            fr: "Limite la taille du cache partagé de traduction (shadercache/). Les entrées les plus anciennes sont retirées sans toucher aux jeux construits.",
            en: "Caps the shared translation cache (shadercache/). Oldest entries are pruned without affecting built games."
        )
    }
    static var shaderCachePruneNow: String { pick(zh: "按上限裁剪", hant: "按上限裁剪", fr: "Réduire maintenant", en: "Trim to limit") }
    static func shaderCachePruned(freed: String) -> String {
        pick(zh: "已裁剪缓存，释放 \(freed)", hant: "已裁剪快取，釋放 \(freed)", fr: "Cache réduit : \(freed) libérés", en: "Cache trimmed: freed \(freed)")
    }
    static var buildSubtitleArchive: String { pick(zh: "管线归档", hant: "管線歸檔", fr: "archive GPU", en: "GPU archive") }
    static var buildSubtitleSlot: String { pick(zh: "槽位", hant: "槽位", fr: "slot", en: "slot") }
    static var essentialsTitle: String { pick(zh: "核心设置", hant: "核心設定", fr: "Essentiel", en: "Essentials") }
    static var essentialsNote: String { pick(zh: "游戏语言、画面比例、分辨率与帧率", hant: "遊戲語言、畫面比例、解析度與影格率", fr: "Langue, écran, résolution et cadence", en: "Language, display, resolution, and frame rate") }
    static var githubTokenTitle: String { pick(zh: "GitHub 只读令牌（可选）", hant: "GitHub 唯讀權杖（選填）", fr: "Jeton GitHub en lecture seule (optionnel)", en: "GitHub read-only token (optional)") }
    static var githubTokenNote: String {
        pick(
            zh: "仅存入本机钥匙串并只发送给 api.github.com，可将共享 IP 的 60 次/小时额度提升至个人 5,000 次/小时。",
            hant: "僅存入本機鑰匙圈並只傳送至 api.github.com，可將共享 IP 的每小時 60 次額度提升至個人 5,000 次。",
            fr: "Enregistré dans le Trousseau et envoyé uniquement à api.github.com (passe la limite de 60 à 5 000 requêtes/heure).",
            en: "Stored in the local Keychain and sent only to api.github.com, raising the limit from 60 to 5,000 requests/hour."
        )
    }
    static var githubTokenPlaceholder: String { pick(zh: "粘贴 github_pat_… 或 ghp_…", hant: "貼上 github_pat_… 或 ghp_…", fr: "Coller github_pat_… ou ghp_…", en: "Paste github_pat_… or ghp_…") }
    static var githubTokenSaved: String { pick(zh: "已保存（5,000 次/小时）", hant: "已儲存（5,000 次/小時）", fr: "Enregistré (5 000/h)", en: "Saved (5,000/hr)") }
    static var githubTokenUnset: String { pick(zh: "未配置（60 次/小时）", hant: "未設定（60 次/小時）", fr: "Non défini (60/h)", en: "Not set (60/hr)") }
    static var githubTokenSave: String { pick(zh: "保存令牌", hant: "儲存權杖", fr: "Enregistrer", en: "Save token") }
    static var githubTokenClear: String { pick(zh: "清除令牌", hant: "清除權杖", fr: "Effacer", en: "Clear") }
    static var githubTokenInvalid: String { pick(zh: "令牌格式无效：不能包含空格或换行。", hant: "權杖格式無效：不能包含空白或換行。", fr: "Jeton invalide : aucun espace ni saut de ligne autorisé.", en: "Invalid token: spaces and line breaks are not allowed.") }
}
