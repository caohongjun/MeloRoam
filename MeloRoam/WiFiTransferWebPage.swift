import Foundation
import MeloRoamCore

/// Generates the self-contained HTML/CSS/JS desktop transfer page served over the local Wi-Fi HTTP server.
enum WiFiTransferWebPage {
    struct Strings: Encodable {
        let pageTitle: String
        let headingPrefix: String
        let headingAccent: String
        let subtitle: String
        let waitingTitle: String
        let waitingSubtitle: String
        let declinedTitle: String
        let declinedSubtitle: String
        let retryButton: String
        let retryFiles: String
        let connectedLabel: String
        let dropTitle: String
        let dropSubtitle: String
        let chooseFiles: String
        let chooseFolder: String
        let noMusic: String
        let readError: String
        let uploadOnlyNote: String
        let quotaRemaining: String
        let quotaReached: String
        let statusQueued: String
        let statusUploading: String
        let statusImporting: String
        let statusImported: String
        let statusDuplicate: String
        let statusUnsupported: String
        let statusQuotaReached: String
        let statusStorageFull: String
        let statusFailed: String
        let summaryUploading: String
        let summaryComplete: String
        let connectionLost: String
        let clearFinished: String
    }

    static func localizedStrings(for language: AppLanguage) -> Strings {
        switch language {
        case .english:
            Strings(
                pageTitle: "MeloRoam · Wi-Fi Transfer",
                headingPrefix: "Add music to your ",
                headingAccent: "library",
                subtitle: "Drag files or folders here, or select them below.",
                waitingTitle: "Waiting for confirmation on your iPhone",
                waitingSubtitle: "Tap Allow on MeloRoam to start transferring music.",
                declinedTitle: "Connection declined",
                declinedSubtitle: "The connection request was declined on your iPhone.",
                retryButton: "Request Again",
                retryFiles: "Retry Remaining Files",
                connectedLabel: "Connected to iPhone",
                dropTitle: "Drop music files or folders here",
                dropSubtitle: "Subfolders are preserved in your library.",
                chooseFiles: "Choose Files",
                chooseFolder: "Choose Folder",
                noMusic: "No supported music files found.",
                readError: "Some items couldn’t be read. Try selecting the folder again.",
                uploadOnlyNote: "Private & local · Upload only · Files stay on your network",
                quotaRemaining: "{n} free song slots remaining",
                quotaReached: "Free library limit reached (100 songs). Upgrade to Pro on iPhone to add more.",
                statusQueued: "Waiting",
                statusUploading: "Uploading",
                statusImporting: "Importing…",
                statusImported: "Imported",
                statusDuplicate: "Duplicate skipped",
                statusUnsupported: "Unsupported format",
                statusQuotaReached: "Free limit reached",
                statusStorageFull: "iPhone storage full",
                statusFailed: "Failed",
                summaryUploading: "{n} files uploading · {pct}%",
                summaryComplete: "Transfer complete · {added} imported",
                connectionLost: "Connection lost. Keep Wi-Fi Transfer open on your iPhone and reload this page.",
                clearFinished: "Clear List"
            )
        case .japanese:
            Strings(
                pageTitle: "MeloRoam · Wi-Fi 転送",
                headingPrefix: "ライブラリに音楽を",
                headingAccent: "追加",
                subtitle: "ファイルやフォルダをドラッグするか、下のボタンで選択してください。",
                waitingTitle: "iPhone での承認を待っています",
                waitingSubtitle: "MeloRoam で「許可」をタップして転送を開始してください。",
                declinedTitle: "接続が拒否されました",
                declinedSubtitle: "iPhone で接続リクエストが拒否されました。",
                retryButton: "もう一度リクエスト",
                retryFiles: "残りのファイルを再試行",
                connectedLabel: "iPhone に接続済み",
                dropTitle: "音楽ファイルやフォルダをここにドロップ",
                dropSubtitle: "ライブラリにフォルダ構成が保存されます。",
                chooseFiles: "ファイルを選択",
                chooseFolder: "フォルダを選択",
                noMusic: "対応する音楽ファイルが見つかりませんでした。",
                readError: "一部の項目を読み込めませんでした。フォルダを選び直してください。",
                uploadOnlyNote: "プライベート＆ローカル · アップロード専用 · 同一ネットワーク内のみで転送",
                quotaRemaining: "無料枠の残り：{n} 曲",
                quotaReached: "無料ライブラリの上限（100曲）に達しました。iPhone で Pro にアップグレードしてください。",
                statusQueued: "待機中",
                statusUploading: "送信中",
                statusImporting: "取り込み中…",
                statusImported: "取り込み完了",
                statusDuplicate: "重複のためスキップ",
                statusUnsupported: "非対応フォーマット",
                statusQuotaReached: "無料枠の上限に到達",
                statusStorageFull: "iPhone の空き容量不足",
                statusFailed: "失敗",
                summaryUploading: "{n} 件を転送中 · {pct}%",
                summaryComplete: "転送完了 · {added} 曲を追加",
                connectionLost: "接続が切断されました。iPhone で Wi-Fi 転送画面を開いたまま再読み込みしてください。",
                clearFinished: "リストをクリア"
            )
        case .korean:
            Strings(
                pageTitle: "MeloRoam · Wi-Fi 전송",
                headingPrefix: "보관함에 음악 ",
                headingAccent: "추가",
                subtitle: "파일 또는 폴더를 끌어다 놓거나 아래에서 선택하세요.",
                waitingTitle: "iPhone에서 연결 승인을 기다리는 중",
                waitingSubtitle: "MeloRoam에서 허용을 탭하여 음악 전송을 시작하세요.",
                declinedTitle: "연결이 거부됨",
                declinedSubtitle: "iPhone에서 연결 요청이 거부되었습니다.",
                retryButton: "다시 요청",
                retryFiles: "남은 파일 다시 시도",
                connectedLabel: "iPhone에 연결됨",
                dropTitle: "음악 파일 또는 폴더를 여기에 놓으세요",
                dropSubtitle: "보관함에 하위 폴더 구조가 유지됩니다.",
                chooseFiles: "파일 선택",
                chooseFolder: "폴더 선택",
                noMusic: "지원되는 음악 파일이 없습니다.",
                readError: "일부 항목을 읽을 수 없습니다. 폴더를 다시 선택하세요.",
                uploadOnlyNote: "로컬 전용 · 업로드만 지원 · 같은 Wi-Fi 네트워크 내에서만 전송",
                quotaRemaining: "무료 보관함 남은 슬롯: {n}곡",
                quotaReached: "무료 보관함 한도(100곡)에 도달했습니다. iPhone에서 Pro로 업그레이드하세요.",
                statusQueued: "대기 중",
                statusUploading: "전송 중",
                statusImporting: "가져오는 중…",
                statusImported: "가져옴",
                statusDuplicate: "중복 건너뜀",
                statusUnsupported: "지원하지 않는 형식",
                statusQuotaReached: "무료 한도 초과",
                statusStorageFull: "iPhone 저장 공간 부족",
                statusFailed: "실패",
                summaryUploading: "{n}개 파일 전송 중 · {pct}%",
                summaryComplete: "전송 완료 · {added}곡 추가됨",
                connectionLost: "연결이 끊어졌습니다. iPhone에서 Wi-Fi 전송 화면을 열어 둔 상태로 새로고침하세요.",
                clearFinished: "목록 지우기"
            )
        case .simplifiedChinese:
            Strings(
                pageTitle: "MeloRoam · Wi-Fi 传输",
                headingPrefix: "将音乐加入你的",
                headingAccent: "音乐库",
                subtitle: "拖入音乐文件或文件夹，也可以在下方选择。",
                waitingTitle: "正在等待 iPhone 确认连接",
                waitingSubtitle: "请在 MeloRoam 中轻点「允许」以开始传输音乐。",
                declinedTitle: "连接已拒绝",
                declinedSubtitle: "iPhone 已拒绝此次连接请求。",
                retryButton: "重新请求",
                retryFiles: "重试未完成的文件",
                connectedLabel: "已连接到 iPhone",
                dropTitle: "将音乐文件或文件夹拖到这里",
                dropSubtitle: "子文件夹层级会保留在曲库的「文件夹」中。",
                chooseFiles: "选择文件",
                chooseFolder: "选择文件夹",
                noMusic: "没有找到支持的音乐文件。",
                readError: "部分项目无法读取，请重新选择文件夹。",
                uploadOnlyNote: "局域网私密传输 · 仅支持上传 · 文件不经过外部服务器",
                quotaRemaining: "免费版剩余可导入额度：{n} 首",
                quotaReached: "已达免费版上限（100 首）。请在 iPhone 上升级 Pro 以继续导入。",
                statusQueued: "等待中",
                statusUploading: "上传中",
                statusImporting: "导入中…",
                statusImported: "已导入",
                statusDuplicate: "已跳过重复项",
                statusUnsupported: "不支持的格式",
                statusQuotaReached: "导入额度不足",
                statusStorageFull: "iPhone 存储空间不足",
                statusFailed: "失败",
                summaryUploading: "正在上传 {n} 个文件 · {pct}%",
                summaryComplete: "传输完成 · 已导入 {added} 首",
                connectionLost: "连接已中断。请保持 iPhone 的 Wi-Fi 传输页面打开并刷新此页面。",
                clearFinished: "清除列表"
            )
        case .traditionalChinese:
            Strings(
                pageTitle: "MeloRoam · Wi-Fi 傳輸",
                headingPrefix: "將音樂加入你的",
                headingAccent: "音樂庫",
                subtitle: "拖入音樂檔案或資料夾，也可以在下方選擇。",
                waitingTitle: "正在等待 iPhone 確認連線",
                waitingSubtitle: "請在 MeloRoam 點一下「允許」以開始傳輸音樂。",
                declinedTitle: "連線已拒絕",
                declinedSubtitle: "iPhone 已拒絕此次連線請求。",
                retryButton: "重新請求",
                retryFiles: "重試未完成的檔案",
                connectedLabel: "已連線至 iPhone",
                dropTitle: "將音樂檔案或資料夾拖放到這裡",
                dropSubtitle: "子資料夾層級會保留在資料庫的「資料夾」中。",
                chooseFiles: "選擇檔案",
                chooseFolder: "選擇資料夾",
                noMusic: "找不到支援的音樂檔案。",
                readError: "無法讀取部分項目，請重新選擇資料夾。",
                uploadOnlyNote: "區域網路私密傳輸 · 僅支援上傳 · 檔案不經外部伺服器",
                quotaRemaining: "免費版剩餘可匯入額度：{n} 首",
                quotaReached: "已達免費版上限（100 首）。請在 iPhone 升級 Pro 以繼續匯入。",
                statusQueued: "等待中",
                statusUploading: "上傳中",
                statusImporting: "匯入中…",
                statusImported: "已匯入",
                statusDuplicate: "重複已略過",
                statusUnsupported: "不支援的格式",
                statusQuotaReached: "匯入額度不足",
                statusStorageFull: "iPhone 儲存空間不足",
                statusFailed: "失敗",
                summaryUploading: "正在上傳 {n} 個檔案 · {pct}%",
                summaryComplete: "傳輸完成 · 已匯入 {added} 首",
                connectionLost: "連線已中斷。請保持 iPhone 的 Wi-Fi 傳輸畫面開啟並重新整理此頁面。",
                clearFinished: "清除列表"
            )
        }
    }

    static func render(language: AppLanguage) -> Data {
        let strings = localizedStrings(for: language)
        let stringsJSON: String
        if let data = try? JSONEncoder().encode(strings), let json = String(data: data, encoding: .utf8) {
            stringsJSON = json.replacingOccurrences(of: "</", with: "<\\/")
        } else {
            stringsJSON = "{}"
        }
        let formatsJSON =
            "["
            + WiFiTransferFormat.supportedExtensions.map { "\"\($0)\"" }.joined(separator: ",")
            + "]"
        let acceptAttr = WiFiTransferFormat.supportedExtensions.map { ".\($0)" }.joined(separator: ",")
        let formatBadgesHTML = WiFiTransferFormat.displayList.components(separatedBy: " · ")
            .map { "<span class=\"fmt\">\($0)</span>" }
            .joined()

        let html = """
            <!doctype html>
            <html lang="\(language.rawValue)">
            <head>
            <meta charset="utf-8">
            <meta name="viewport" content="width=device-width, initial-scale=1">
            <title>\(escapeHTML(strings.pageTitle))</title>
            <style>
            :root {
              --bg: #121212;
              --surface-low: #181818;
              --surface: #1E1E1E;
              --surface-high: #282828;
              --accent: #F96D2B;
              --accent-hover: #FF7E42;
              --accent-soft: #3A2014;
              --text: #F5F5F5;
              --muted: #9A9A9A;
              --border: #2C2C2E;
              --success: #34C759;
              --warning: #FF9F0A;
              --error: #FF453A;
              --mono: ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace;
              --sans: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Segoe UI", Roboto, Helvetica, Arial, sans-serif;
            }
            * { box-sizing: border-box; }
            html, body {
              margin: 0; padding: 0; min-height: 100%;
              background: radial-gradient(900px 420px at 50% -120px, rgba(249,109,43,0.14), transparent 70%), var(--bg);
              color: var(--text); font-family: var(--sans);
              -webkit-font-smoothing: antialiased;
            }
            .wrap {
              max-width: 720px; margin: 0 auto; padding: 48px 20px 64px;
            }
            .brand {
              display: flex; align-items: center; justify-content: center; gap: 10px;
              margin-bottom: 18px;
            }
            .vinyl {
              width: 30px; height: 30px; border-radius: 50%;
              background: radial-gradient(circle at center, var(--accent) 0 28%, #121212 29% 35%, #242424 36% 100%);
              border: 1px solid rgba(255,255,255,0.12);
              flex-shrink: 0;
            }
            .brand-name { font-weight: 600; font-size: 16px; letter-spacing: -0.01em; }
            h1 {
              margin: 0 0 8px; text-align: center; font-size: 32px; font-weight: 600;
              letter-spacing: -0.025em; line-height: 1.18;
            }
            h1 .accent { color: var(--accent); }
            .sub {
              margin: 0 0 22px; text-align: center; color: var(--muted); font-size: 15px;
            }
            .formats {
              display: flex; flex-wrap: wrap; justify-content: center; gap: 8px;
              margin-bottom: 24px;
            }
            .fmt {
              font-family: var(--mono); font-size: 11px; font-weight: 600;
              color: var(--muted); background: var(--surface);
              border: 1px solid var(--border); border-radius: 8px;
              padding: 4px 10px; letter-spacing: 0.04em;
            }
            .card {
              background: var(--surface); border: 1px solid var(--border);
              border-radius: 24px; padding: 28px;
            }
            .status-bar {
              display: flex; align-items: center; justify-content: space-between; gap: 12px;
              margin-bottom: 16px; flex-wrap: wrap;
            }
            .pill {
              display: inline-flex; align-items: center; gap: 8px;
              font-size: 13px; font-weight: 500; color: var(--text);
              background: var(--surface-high); border: 1px solid var(--border);
              border-radius: 999px; padding: 6px 12px;
            }
            .dot {
              width: 8px; height: 8px; border-radius: 50%; background: var(--warning);
            }
            .dot.ok { background: var(--success); }
            .dot.err { background: var(--error); }
            .quota {
              font-family: var(--mono); font-size: 12px; color: var(--muted);
            }
            .quota.warn { color: var(--warning); }
            .gate {
              text-align: center; padding: 28px 12px;
            }
            .spinner {
              width: 36px; height: 36px; margin: 0 auto 18px;
              border: 3px solid var(--surface-high); border-top-color: var(--accent);
              border-radius: 50%; animation: spin 0.9s linear infinite;
            }
            @keyframes spin { to { transform: rotate(360deg); } }
            .gate h2 { margin: 0 0 8px; font-size: 19px; font-weight: 600; }
            .gate p { margin: 0 0 20px; color: var(--muted); font-size: 14px; }
            .dropzone {
              border: 1.5px dashed rgba(249,109,43,0.5);
              background: linear-gradient(180deg, rgba(58,32,20,0.22), rgba(30,30,30,0.4));
              border-radius: 20px; padding: 40px 20px; text-align: center;
              cursor: pointer; transition: border-color 140ms ease, background 140ms ease, transform 140ms ease;
            }
            .dropzone.drag {
              border-color: var(--accent);
              background: rgba(249,109,43,0.12);
              transform: scale(1.005);
            }
            .drop-icon {
              width: 52px; height: 52px; margin: 0 auto 14px;
              border-radius: 16px; background: var(--accent-soft);
              border: 1px solid rgba(249,109,43,0.35);
              display: flex; align-items: center; justify-content: center;
              color: var(--accent);
            }
            .pickers { display: flex; gap: 10px; justify-content: center; flex-wrap: wrap; }
            .drop-title { font-size: 17px; font-weight: 600; margin: 0 0 4px; }
            .drop-sub { font-size: 13px; color: var(--muted); margin: 0 0 18px; }
            .btn {
              display: inline-flex; align-items: center; justify-content: center; gap: 8px;
              background: var(--accent); color: #121212;
              border: none; border-radius: 999px; padding: 11px 22px;
              font-size: 14px; font-weight: 600; cursor: pointer;
              transition: background 120ms ease, opacity 120ms ease;
            }
            .btn:hover { background: var(--accent-hover); }
            .btn:disabled { opacity: 0.45; cursor: not-allowed; }
            .btn-secondary {
              background: var(--surface-high); color: var(--text);
              border: 1px solid var(--border);
            }
            .btn-secondary:hover { background: #333333; }
            .note {
              margin-top: 14px; text-align: center; font-size: 12px; color: var(--muted);
            }
            .banner {
              margin-top: 16px; padding: 12px 16px; border-radius: 14px;
              font-size: 13px; line-height: 1.45; display: none;
            }
            .banner.show { display: block; }
            .banner.err {
              background: rgba(255,69,58,0.14); border: 1px solid rgba(255,69,58,0.35); color: #FFB4AF;
            }
            .banner.warn {
              background: rgba(255,159,10,0.14); border: 1px solid rgba(255,159,10,0.35); color: #FFD48A;
            }
            .queue-card {
              margin-top: 18px; background: var(--surface); border: 1px solid var(--border);
              border-radius: 20px; overflow: hidden; display: none;
            }
            .queue-card.show { display: block; }
            .queue-head {
              padding: 16px 20px 12px; border-bottom: 1px solid var(--border);
            }
            .queue-head-row {
              display: flex; align-items: center; justify-content: space-between; gap: 12px;
              margin-bottom: 10px;
            }
            .queue-title { font-size: 14px; font-weight: 600; }
            .queue-meta { font-family: var(--mono); font-size: 12px; color: var(--muted); }
            .bar-track {
              height: 6px; border-radius: 999px; background: var(--surface-high); overflow: hidden;
            }
            .bar-fill {
              height: 100%; width: 0%; background: var(--accent);
              border-radius: 999px; transition: width 120ms ease-out;
            }
            .file-list { list-style: none; margin: 0; padding: 0; }
            .file-row {
              display: flex; align-items: center; gap: 12px;
              padding: 12px 20px; border-top: 1px solid var(--border);
            }
            .file-row:first-child { border-top: none; }
            .file-ico {
              width: 34px; height: 34px; border-radius: 10px;
              background: var(--surface-high); border: 1px solid var(--border);
              display: flex; align-items: center; justify-content: center;
              color: var(--muted); flex-shrink: 0;
            }
            .file-main { flex: 1; min-width: 0; }
            .file-name {
              font-size: 14px; font-weight: 500;
              white-space: nowrap; overflow: hidden; text-overflow: ellipsis;
            }
            .file-sub {
              font-family: var(--mono); font-size: 11px; color: var(--muted); margin-top: 2px;
            }
            .file-bar {
              margin-top: 6px; height: 3px; border-radius: 999px;
              background: var(--surface-high); overflow: hidden; display: none;
            }
            .file-bar.show { display: block; }
            .file-bar > div { height: 100%; width: 0%; background: var(--accent); transition: width 90ms linear; }
            .badge {
              font-size: 12px; font-weight: 600; white-space: nowrap; flex-shrink: 0;
              padding: 4px 10px; border-radius: 999px;
            }
            .badge.queued { color: var(--muted); background: var(--surface-high); }
            .badge.active { color: var(--accent); background: var(--accent-soft); }
            .badge.ok { color: var(--success); background: rgba(52,199,89,0.14); }
            .badge.warn { color: var(--warning); background: rgba(255,159,10,0.14); }
            .badge.err { color: var(--error); background: rgba(255,69,58,0.14); }
            .queue-foot {
              display: flex; justify-content: flex-end; padding: 10px 16px;
              border-top: 1px solid var(--border); background: var(--surface-low);
            }
            .link-btn {
              background: none; border: none; color: var(--muted); font-size: 12px;
              font-weight: 600; cursor: pointer; padding: 4px 8px;
            }
            .link-btn:hover { color: var(--text); }
            .hidden { display: none !important; }
            </style>
            </head>
            <body>
            <div class="wrap">
              <div class="brand">
                <span class="vinyl" aria-hidden="true"></span>
                <span class="brand-name">MeloRoam</span>
              </div>
              <h1>\(escapeHTML(strings.headingPrefix))<span class="accent">\(escapeHTML(strings.headingAccent))</span></h1>
              <p class="sub">\(escapeHTML(strings.subtitle))</p>
              <div class="formats">\(formatBadgesHTML)</div>

              <div class="card">
                <div id="gateWaiting" class="gate">
                  <div class="spinner" aria-hidden="true"></div>
                  <h2>\(escapeHTML(strings.waitingTitle))</h2>
                  <p>\(escapeHTML(strings.waitingSubtitle))</p>
                </div>

                <div id="gateDeclined" class="gate hidden">
                  <h2>\(escapeHTML(strings.declinedTitle))</h2>
                  <p>\(escapeHTML(strings.declinedSubtitle))</p>
                  <button id="retryBtn" class="btn" type="button">\(escapeHTML(strings.retryButton))</button>
                </div>

                <div id="uploadArea" class="hidden">
                  <div class="status-bar">
                    <div class="pill"><span id="statusDot" class="dot ok"></span><span id="statusText">\(escapeHTML(strings.connectedLabel))</span></div>
                    <div id="quotaText" class="quota"></div>
                  </div>
                  <div id="dropzone" class="dropzone" role="button" tabindex="0">
                    <div class="drop-icon" aria-hidden="true">
                      <svg width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
                        <path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4"/>
                        <polyline points="17 8 12 3 7 8"/>
                        <line x1="12" y1="3" x2="12" y2="15"/>
                      </svg>
                    </div>
                    <p class="drop-title">\(escapeHTML(strings.dropTitle))</p>
                    <p class="drop-sub">\(escapeHTML(strings.dropSubtitle))</p>
                    <div class="pickers">
                      <button id="chooseBtn" class="btn" type="button">+ \(escapeHTML(strings.chooseFiles))</button>
                      <button id="folderBtn" class="btn btn-secondary" type="button">+ \(escapeHTML(strings.chooseFolder))</button>
                    </div>
                  </div>
                  <input id="folderInput" type="file" multiple webkitdirectory class="hidden">
                  <input id="fileInput" type="file" multiple accept="\(acceptAttr)" class="hidden">
                  <div class="note">\(escapeHTML(strings.uploadOnlyNote))</div>
                </div>

                <div id="errorBanner" class="banner err"></div>
                <div id="warnBanner" class="banner warn"></div>
              </div>

              <div id="queueCard" class="queue-card">
                <div class="queue-head">
                  <div class="queue-head-row">
                    <span id="queueTitle" class="queue-title"></span>
                    <span id="queueMeta" class="queue-meta"></span>
                  </div>
                  <div class="bar-track"><div id="overallBar" class="bar-fill"></div></div>
                </div>
                <ul id="fileList" class="file-list"></ul>
                <div class="queue-foot">
                  <button id="resumeBtn" class="link-btn hidden" type="button">\(escapeHTML(strings.retryFiles))</button>
                  <button id="clearBtn" class="link-btn" type="button">\(escapeHTML(strings.clearFinished))</button>
                </div>
              </div>
            </div>

            <script>
            (function() {
              const S = \(stringsJSON);
              const SUPPORTED = new Set(\(formatsJSON));

              let sessionId = null;
              let token = null;
              let isPro = false;
              let remainingSlots = null;
              let pollTimer = null;
              let isUploading = false;
              const queue = [];

              const gateWaiting = document.getElementById('gateWaiting');
              const gateDeclined = document.getElementById('gateDeclined');
              const uploadArea = document.getElementById('uploadArea');
              const retryBtn = document.getElementById('retryBtn');
              const statusDot = document.getElementById('statusDot');
              const statusText = document.getElementById('statusText');
              const quotaText = document.getElementById('quotaText');
              const dropzone = document.getElementById('dropzone');
              const chooseBtn = document.getElementById('chooseBtn');
              const folderBtn = document.getElementById('folderBtn');
              const folderInput = document.getElementById('folderInput');
              const fileInput = document.getElementById('fileInput');
              const errorBanner = document.getElementById('errorBanner');
              const warnBanner = document.getElementById('warnBanner');
              const queueCard = document.getElementById('queueCard');
              const queueTitle = document.getElementById('queueTitle');
              const queueMeta = document.getElementById('queueMeta');
              const overallBar = document.getElementById('overallBar');
              const fileList = document.getElementById('fileList');
              const resumeBtn = document.getElementById('resumeBtn');
              const clearBtn = document.getElementById('clearBtn');

              function fmtBytes(n) {
                if (!n || n <= 0) return '0 B';
                const u = ['B', 'KB', 'MB', 'GB'];
                let i = 0, v = n;
                while (v >= 1024 && i < u.length - 1) { v /= 1024; i++; }
                return (i === 0 ? v : v.toFixed(1)) + ' ' + u[i];
              }

              function extOf(name) {
                const idx = name.lastIndexOf('.');
                return idx > 0 ? name.slice(idx + 1).toLowerCase() : '';
              }

              function uid() {
                return Math.random().toString(36).slice(2) + Date.now().toString(36);
              }

              function showError(msg) {
                errorBanner.textContent = msg;
                errorBanner.classList.add('show');
              }
              function clearError() {
                errorBanner.textContent = '';
                errorBanner.classList.remove('show');
              }
              function showWarn(msg) {
                warnBanner.textContent = msg;
                warnBanner.classList.add('show');
              }
              function clearWarn() {
                warnBanner.textContent = '';
                warnBanner.classList.remove('show');
              }

              function updateQuotaUI() {
                if (isPro || remainingSlots === null || remainingSlots === undefined) {
                  quotaText.textContent = '';
                  quotaText.classList.remove('warn');
                  clearWarn();
                  return;
                }
                if (remainingSlots <= 0) {
                  quotaText.textContent = S.statusQuotaReached;
                  quotaText.classList.add('warn');
                  showWarn(S.quotaReached);
                } else {
                  quotaText.textContent = S.quotaRemaining.replace('{n}', String(remainingSlots));
                  quotaText.classList.toggle('warn', remainingSlots <= 10);
                  clearWarn();
                }
              }

              async function requestSession() {
                clearError();
                gateWaiting.classList.remove('hidden');
                gateDeclined.classList.add('hidden');
                uploadArea.classList.add('hidden');
                try {
                  const res = await fetch('/api/session/request', { method: 'POST' });
                  if (!res.ok) throw new Error('HTTP ' + res.status);
                  const data = await res.json();
                  sessionId = data.sessionId;
                  handleSessionPayload(data);
                  if (data.status === 'pending') startPolling();
                } catch (e) {
                  showError(S.connectionLost);
                }
              }

              function startPolling() {
                if (pollTimer) clearInterval(pollTimer);
                pollTimer = setInterval(async () => {
                  if (!sessionId) return;
                  try {
                    const res = await fetch('/api/session/status?id=' + encodeURIComponent(sessionId));
                    if (!res.ok) throw new Error('HTTP ' + res.status);
                    const data = await res.json();
                    handleSessionPayload(data);
                  } catch (e) {
                    clearInterval(pollTimer);
                    pollTimer = null;
                    statusDot.className = 'dot err';
                    showError(S.connectionLost);
                  }
                }, 900);
              }

              function handleSessionPayload(data) {
                if (typeof data.isPro === 'boolean') isPro = data.isPro;
                if (data.remainingSlots !== undefined) remainingSlots = data.remainingSlots;
                if (data.status === 'approved' && data.token) {
                  token = data.token;
                  if (pollTimer) { clearInterval(pollTimer); pollTimer = null; }
                  gateWaiting.classList.add('hidden');
                  gateDeclined.classList.add('hidden');
                  uploadArea.classList.remove('hidden');
                  statusDot.className = 'dot ok';
                  statusText.textContent = S.connectedLabel;
                  updateQuotaUI();
                } else if (data.status === 'declined') {
                  if (pollTimer) { clearInterval(pollTimer); pollTimer = null; }
                  gateWaiting.classList.add('hidden');
                  uploadArea.classList.add('hidden');
                  gateDeclined.classList.remove('hidden');
                }
              }

              retryBtn.addEventListener('click', () => requestSession());

              chooseBtn.addEventListener('click', (e) => {
                e.stopPropagation();
                fileInput.click();
              });
              folderBtn.classList.toggle('hidden', !('webkitdirectory' in folderInput));
              folderBtn.addEventListener('click', (e) => {
                e.stopPropagation();
                folderInput.click();
              });
              dropzone.addEventListener('click', () => fileInput.click());
              dropzone.addEventListener('keydown', (e) => {
                if (e.target !== dropzone) return;
                if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); fileInput.click(); }
              });
              dropzone.addEventListener('dragover', (e) => {
                e.preventDefault();
                dropzone.classList.add('drag');
              });
              dropzone.addEventListener('dragleave', () => dropzone.classList.remove('drag'));
              async function collectEntry(entry, folder, files) {
                if (entry.isFile) {
                  if (folder && !SUPPORTED.has(extOf(entry.name))) return;
                  const file = await new Promise((resolve, reject) => entry.file(resolve, reject));
                  files.push({ file, folder });
                  return;
                }
                const path = folder ? folder + '/' + entry.name : entry.name;
                const reader = entry.createReader();
                // Chromium can return only 100 entries per call.
                while (true) {
                  const children = await new Promise((resolve, reject) => reader.readEntries(resolve, reject));
                  if (!children.length) break;
                  for (const child of children) await collectEntry(child, path, files);
                }
              }

              dropzone.addEventListener('drop', async (e) => {
                e.preventDefault();
                dropzone.classList.remove('drag');
                if (!token || !e.dataTransfer) return;
                // Capture every handle before yielding. The drag data store expires after drop.
                const items = Array.from(e.dataTransfer.items || []).filter(i => i.kind === 'file');
                if (!items.length) return enqueueSelection(e.dataTransfer.files);
                const entries = items.map(i => i.webkitGetAsEntry?.() || i.getAsFile());
                const files = [];
                try {
                  for (const entry of entries) {
                    if (!entry) throw new Error(S.readError);
                    if (entry.isDirectory || entry.isFile) await collectEntry(entry, '', files);
                    else files.push({ file: entry, folder: '' });
                  }
                  enqueueFiles(files);
                } catch (_) {
                  showError(S.readError);
                }
              });

              function enqueueSelection(selection) {
                const files = Array.from(selection, file => {
                  const path = file.webkitRelativePath || '';
                  return { file, folder: path.slice(0, path.lastIndexOf('/')) };
                });
                enqueueFiles(files);
              }

              for (const input of [fileInput, folderInput]) {
                input.addEventListener('change', () => {
                  if (input.files.length) enqueueSelection(input.files);
                  input.value = '';
                });
              }

              function canRetry(item) {
                return ['failed', 'storage_full', 'quota_reached'].includes(item.status);
              }

              resumeBtn.addEventListener('click', async () => {
                if (isUploading) return;
                const paused = queue.filter(canRetry);
                if (!paused.length) return;
                for (const item of paused) item.status = 'queued';
                renderQueue();
                await notifyBatchStart(paused.map(({id, name, size}) => ({id, name, size, supported: true})));
                if (!isUploading) processQueue();
              });

              clearBtn.addEventListener('click', () => {
                if (isUploading) return;
                queue.length = 0;
                renderQueue();
              });

              function enqueueFiles(incoming) {
                if (!token) return;
                clearError();
                const batchPayload = [];
                for (const { file, folder } of incoming) {
                  const id = uid();
                  const supported = SUPPORTED.has(extOf(file.name));
                  if (folder && !supported) continue;
                  const item = {
                    id,
                    file,
                    folder,
                    name: folder ? folder + '/' + file.name : file.name,
                    size: file.size || 0,
                    loaded: 0,
                    status: supported ? 'queued' : 'unsupported',
                    message: ''
                  };
                  queue.push(item);
                  batchPayload.push({ id: item.id, name: item.name, size: item.size, supported });
                }
                if (!batchPayload.length) return showError(S.noMusic);
                renderQueue();
                notifyBatchStart(batchPayload).then(() => {
                  if (!isUploading) processQueue();
                });
              }

              async function notifyBatchStart(items) {
                // Keep each manifest below the server's 256 KiB limit, including UTF-8 paths.
                const body = JSON.stringify({ items });
                if (items.length > 1 && new Blob([body]).size > 256 * 1024) {
                  const mid = Math.floor(items.length / 2);
                  await notifyBatchStart(items.slice(0, mid));
                  await notifyBatchStart(items.slice(mid));
                  return;
                }
                try {
                  const response = await fetch('/api/batch/start', {
                    method: 'POST',
                    headers: {
                      'Content-Type': 'application/json',
                      'X-Session-Token': token
                    },
                    body
                  });
                  if (response.ok) handleSessionPayload(await response.json());
                  updateQuotaUI();
                } catch (_) {}
              }

              async function notifyBatchComplete() {
                try {
                  await fetch('/api/batch/complete', {
                    method: 'POST',
                    headers: { 'X-Session-Token': token }
                  });
                } catch (_) {}
              }

              async function processQueue() {
                isUploading = true;
                while (true) {
                  const next = queue.find(i => i.status === 'queued');
                  if (!next) break;
                  if (!isPro && remainingSlots === 0) {
                    for (const item of queue) {
                      if (item.status === 'queued') item.status = 'quota_reached';
                    }
                    break;
                  }
                  await uploadOne(next);
                  renderQueue();
                }
                isUploading = false;
                renderQueue();
                await notifyBatchComplete();
              }

              function uploadOne(item) {
                return new Promise((resolve) => {
                  item.status = 'uploading';
                  item.loaded = 0;
                  renderQueue();

                  const xhr = new XMLHttpRequest();
                  const url = '/api/upload?id=' + encodeURIComponent(item.id)
                    + '&filename=' + encodeURIComponent(item.file.name)
                    + (item.folder ? '&folder=' + encodeURIComponent(item.folder) : '');
                  xhr.open('POST', url, true);
                  xhr.setRequestHeader('X-Session-Token', token);
                  xhr.setRequestHeader('Content-Type', 'application/octet-stream');

                  xhr.upload.onprogress = (ev) => {
                    if (ev.lengthComputable) {
                      item.loaded = ev.loaded;
                      if (ev.loaded >= ev.total) item.status = 'importing';
                      renderQueue();
                    }
                  };

                  xhr.onload = () => {
                    let payload = null;
                    try { payload = JSON.parse(xhr.responseText); } catch (_) {}
                    if (payload && payload.remainingSlots !== undefined) {
                      remainingSlots = payload.remainingSlots;
                      updateQuotaUI();
                    }
                    if (xhr.status === 403 && (!payload || payload.status === 'unauthorized')) {
                      item.status = 'failed';
                      statusDot.className = 'dot err';
                      showError(S.connectionLost);
                      resolve();
                      return;
                    }
                    const st = payload && payload.status;
                    if (st === 'imported') {
                      item.status = 'imported';
                      item.loaded = item.size;
                    } else if (st === 'duplicate') {
                      item.status = 'duplicate';
                      item.loaded = item.size;
                    } else if (st === 'quota_reached') {
                      item.status = 'quota_reached';
                      item.loaded = item.size;
                      showWarn(S.quotaReached);
                    } else if (st === 'storage_full') {
                      item.status = 'storage_full';
                      item.loaded = item.size;
                      showError(S.statusStorageFull);
                    } else if (st === 'unsupported') {
                      item.status = 'unsupported';
                      item.loaded = item.size;
                    } else {
                      item.status = 'failed';
                      item.message = (payload && payload.message) || '';
                    }
                    resolve();
                  };

                  xhr.onerror = () => {
                    item.status = 'failed';
                    statusDot.className = 'dot err';
                    showError(S.connectionLost);
                    resolve();
                  };

                  xhr.send(item.file);
                });
              }

              function badgeFor(item) {
                switch (item.status) {
                  case 'queued': return [S.statusQueued, 'queued'];
                  case 'uploading': {
                    const pct = item.size > 0 ? Math.min(99, Math.round(item.loaded * 100 / item.size)) : 0;
                    return [pct + '%', 'active'];
                  }
                  case 'importing': return [S.statusImporting, 'active'];
                  case 'imported': return [S.statusImported, 'ok'];
                  case 'duplicate': return [S.statusDuplicate, 'warn'];
                  case 'unsupported': return [S.statusUnsupported, 'err'];
                  case 'quota_reached': return [S.statusQuotaReached, 'warn'];
                  case 'storage_full': return [S.statusStorageFull, 'err'];
                  default: return [S.statusFailed, 'err'];
                }
              }

              function renderQueue() {
                if (!queue.length) {
                  queueCard.classList.remove('show');
                  return;
                }
                queueCard.classList.add('show');

                let totalBytes = 0, doneBytes = 0, addedCount = 0, activeCount = 0;
                for (const item of queue) {
                  const sz = item.size || 0;
                  totalBytes += sz;
                  const terminal = item.status !== 'queued' && item.status !== 'uploading' && item.status !== 'importing';
                  doneBytes += terminal ? sz : Math.min(item.loaded, sz);
                  if (item.status === 'imported') addedCount++;
                  if (!terminal) activeCount++;
                }
                const pct = totalBytes > 0 ? Math.round(doneBytes * 100 / totalBytes) : (activeCount === 0 ? 100 : 0);
                overallBar.style.width = pct + '%';

                if (activeCount > 0) {
                  queueTitle.textContent = S.summaryUploading
                    .replace('{n}', String(activeCount))
                    .replace('{pct}', String(pct));
                } else {
                  queueTitle.textContent = S.summaryComplete.replace('{added}', String(addedCount));
                }
                queueMeta.textContent = fmtBytes(doneBytes) + ' / ' + fmtBytes(totalBytes);
                clearBtn.disabled = isUploading;
                resumeBtn.classList.toggle('hidden', isUploading || !queue.some(canRetry));

                fileList.innerHTML = '';
                for (const item of queue) {
                  const li = document.createElement('li');
                  li.className = 'file-row';

                  const ico = document.createElement('div');
                  ico.className = 'file-ico';
                  ico.innerHTML = '<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M9 18V5l12-2v13"/><circle cx="6" cy="18" r="3"/><circle cx="18" cy="16" r="3"/></svg>';

                  const main = document.createElement('div');
                  main.className = 'file-main';

                  const nameEl = document.createElement('div');
                  nameEl.className = 'file-name';
                  nameEl.textContent = item.name;
                  nameEl.title = item.name;

                  const subEl = document.createElement('div');
                  subEl.className = 'file-sub';
                  subEl.textContent = fmtBytes(item.size) + (item.message ? ' · ' + item.message : '');

                  const bar = document.createElement('div');
                  bar.className = 'file-bar' + (item.status === 'uploading' || item.status === 'importing' ? ' show' : '');
                  const fill = document.createElement('div');
                  const itemPct = item.size > 0 ? Math.min(100, Math.round(item.loaded * 100 / item.size)) : 0;
                  fill.style.width = (item.status === 'importing' ? 100 : itemPct) + '%';
                  bar.appendChild(fill);

                  main.appendChild(nameEl);
                  main.appendChild(subEl);
                  main.appendChild(bar);

                  const [label, cls] = badgeFor(item);
                  const badge = document.createElement('span');
                  badge.className = 'badge ' + cls;
                  badge.textContent = label;

                  li.appendChild(ico);
                  li.appendChild(main);
                  li.appendChild(badge);
                  fileList.appendChild(li);
                }
              }

              requestSession();
            })();
            </script>
            </body>
            </html>
            """
        return Data(html.utf8)
    }

    private static func escapeHTML(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
