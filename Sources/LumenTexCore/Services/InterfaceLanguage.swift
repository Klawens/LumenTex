import Foundation

public enum InterfaceLanguage: String, CaseIterable {
    case en, zh, ja, ko, de

    public var name: String {
        switch self {
        case .en: return "English"
        case .zh: return "简体中文"
        case .ja: return "日本語"
        case .ko: return "한국어"
        case .de: return "Deutsch"
        }
    }

    private static let key = "interfaceLanguage"
    public static var current: Self {
        get {
            let code = UserDefaults.standard.string(forKey: key) ?? "en"
            return Self(rawValue: String(code.prefix(2))) ?? .en
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: key) }
    }

    public func text(_ english: String) -> String {
        guard self != .en, let row = Self.catalog[english] else { return english }
        return row[Self.allCases.firstIndex(of: self)!]
    }

    public func translatedLabel(_ value: String) -> String {
        let index = Self.allCases.firstIndex(of: self)!
        guard let source = Self.catalog.first(where: { $0.value[index] == value })?.key else { return value }
        return Self.current.text(source)
    }

    static let catalog: [String:[String]] = {
        var table = [String:[String]]()
        for line in rows.split(separator: "\n") {
            let columns = line.components(separatedBy: "|")
            precondition(columns.count == allCases.count, "Incomplete translation for \(columns[0])")
            table[columns[0]] = columns
        }
        return table
    }()

    // Stable English keys, followed by Simplified Chinese, Japanese, Korean and German.
    private static let rows = """
About LumenTex|关于 LumenTex|LumenTex について|LumenTex 정보|Über LumenTex
Settings...|设置…|設定…|설정…|Einstellungen …
Hide LumenTex|隐藏 LumenTex|LumenTex を隠す|LumenTex 가리기|LumenTex ausblenden
Hide Others|隐藏其他应用|ほかを隠す|기타 가리기|Andere ausblenden
Show All|全部显示|すべて表示|모두 보기|Alle einblenden
Quit LumenTex|退出 LumenTex|LumenTex を終了|LumenTex 종료|LumenTex beenden
File|文件|ファイル|파일|Datei
New File...|新建文件…|新規ファイル…|새 파일…|Neue Datei …
Open Project Folder or File...|打开项目文件夹或文件…|プロジェクトまたはファイルを開く…|프로젝트 폴더 또는 파일 열기…|Projektordner oder Datei öffnen …
Open Recent Project|打开最近的项目|最近のプロジェクト|최근 프로젝트 열기|Letztes Projekt öffnen
Save|保存|保存|저장|Sichern
Save As...|另存为…|別名で保存…|다른 이름으로 저장…|Sichern unter …
Save All|全部保存|すべて保存|모두 저장|Alle sichern
Close Tab|关闭标签页|タブを閉じる|탭 닫기|Tab schließen
Edit|编辑|編集|편집|Bearbeiten
Undo|撤销|取り消す|실행 취소|Widerrufen
Redo|重做|やり直す|다시 실행|Wiederholen
Cut|剪切|カット|오려두기|Ausschneiden
Copy|复制|コピー|복사|Kopieren
Paste|粘贴|ペースト|붙여넣기|Einsetzen
Select All|全选|すべて選択|모두 선택|Alles auswählen
Format|格式化|整形|서식|Formatieren
One sentence per line in the selection or current file|选区内每句一行，未选择时处理当前文件|選択範囲または現在のファイルを一文ずつ改行|선택 영역 또는 현재 파일에서 한 문장씩 줄 바꿈|Ein Satz pro Zeile in Auswahl oder aktueller Datei
No sentence breaks added|没有新增换行|改行の追加なし|추가한 줄 바꿈 없음|Keine neuen Umbrüche
Line breaks added: %@|已换行 %@ 处|%@ 件の改行を追加|줄 바꿈 %@개 추가|%@ Umbrüche eingefügt
Toggle Comment|切换注释|コメント切替|주석 전환|Kommentar umschalten
Indent|增加缩进|インデントを増やす|들여쓰기|Einrücken
Outdent|减少缩进|インデントを減らす|내어쓰기|Ausrücken
Go to Line...|跳转到行…|行へ移動…|줄로 이동…|Gehe zu Zeile …
Show Autocomplete|显示自动补全|入力候補を表示|자동 완성 보기|Vervollständigen
Toggle LaTeX-Aware Spell Check|切换 LaTeX 拼写检查|LaTeX スペルチェック切替|LaTeX 맞춤법 검사 전환|LaTeX-Rechtschreibung umschalten
Insert|插入|挿入|삽입|Einfügen
Symbols & Snippets Picker...|符号与代码片段…|記号とスニペット…|기호 및 코드 조각…|Symbole und Vorlagen …
Preview Equation at Cursor|预览光标处公式|カーソル位置の数式を表示|커서 위치 수식 미리보기|Formel am Cursor anzeigen
Find|查找|検索|찾기|Suchen
Find in Active Pane (Editor / PDF)|在当前窗格查找（编辑器 / PDF）|現在のペインで検索|현재 창에서 찾기|Im aktiven Bereich suchen
Find & Replace in Source...|在源码中查找和替换…|ソースで検索と置換…|소스에서 찾기 및 바꾸기…|Im Quelltext ersetzen …
Find in PDF...|在 PDF 中查找…|PDF 内を検索…|PDF에서 찾기…|In PDF suchen …
Find Next|查找下一个|次を検索|다음 찾기|Weitersuchen
Find Previous|查找上一个|前を検索|이전 찾기|Rückwärts suchen
Build|构建|ビルド|빌드|Erstellen
Compile / Stop|编译 / 停止|コンパイル / 停止|컴파일 / 중지|Kompilieren / Stoppen
Preview Failed Build PDF|预览编译失败的 PDF|失敗時の PDF を表示|빌드 실패 PDF 미리보기|PDF bei Fehler anzeigen
Clean & Recompile|清理并重新编译|消去して再コンパイル|정리 후 다시 컴파일|Bereinigen und neu kompilieren
Jump to PDF (SyncTeX)|跳转到 PDF (SyncTeX)|PDF へ移動 (SyncTeX)|PDF로 이동 (SyncTeX)|Zum PDF springen (SyncTeX)
Toggle Build Issues & Log|显示或隐藏问题与日志|問題とログを切替|문제 및 로그 전환|Probleme und Protokoll ein-/ausblenden
Clean Residual Build Files (.aux, .log, .latexmk...)|清理编译残留文件…|生成ファイルを消去…|빌드 잔여 파일 정리…|Hilfsdateien entfernen …
Manuscript|稿件|原稿|원고|Manuskript
Ask Codex…|询问 Codex…|Codex に質問…|Codex에 질문…|Codex fragen …
Connect Codex Conversation…|连接 Codex 对话…|Codex 会話に接続…|Codex 대화 연결…|Codex-Chat verbinden …
View|显示|表示|보기|Darstellung
Toggle Sidebar|显示或隐藏侧边栏|サイドバー切替|사이드바 전환|Seitenleiste umschalten
Reset Left/Right Split (50/50)|重置左右分栏 (50/50)|左右を均等に分割|좌우 균등 분할|Gleichmäßig aufteilen
Editor Theme|编辑器主题|テーマ|편집기 테마|Editor-Design
Light Themes|浅色主题|ライトテーマ|밝은 테마|Helle Designs
Dark Themes|深色主题|ダークテーマ|어두운 테마|Dunkle Designs
Toggle Fold at Cursor|折叠或展开光标所在块|折りたたみ切替|커서 블록 접기 전환|Block am Cursor umschalten
Fold All Blocks|折叠全部|すべて折りたたむ|모두 접기|Alles einklappen
Unfold All Blocks|展开全部|すべて展開|모두 펼치기|Alles ausklappen
Zoom In|放大|拡大|확대|Vergrößern
Zoom Out|缩小|縮小|축소|Verkleinern
Reset Zoom / Fit Width|重置缩放 / 适合宽度|倍率を戻す / 幅に合わせる|배율 초기화 / 너비 맞춤|Zoom zurücksetzen / Breite anpassen
Window|窗口|ウインドウ|윈도우|Fenster
Minimize|最小化|しまう|최소화|Minimieren
Zoom|缩放|ズーム|확대/축소|Zoomen
No Recent Projects|无最近项目|最近の項目なし|최근 프로젝트 없음|Keine letzten Projekte
Language|界面语言|表示言語|화면 언어|Sprache
%@ online|%@ 人在线|%@ 人オンライン|%@명 접속 중|%@ online
Connecting…|连接中…|接続中…|연결 중…|Verbinde …
Reconnecting…|正在重连…|再接続中…|다시 연결 중…|Verbinde erneut …
Retry now|立即重试|今すぐ再試行|지금 재시도|Jetzt erneut versuchen
Offline|已停用|オフ|꺼짐|Deaktiviert
Online by version|各版本在线人数|バージョン別の接続数|버전별 접속자|Online nach Version
No connection|无法连接|接続できません|연결 안 됨|Keine Verbindung
Platform, version and random session · 90 s|平台、版本和随机会话 · 90 秒|プラットフォーム、バージョン、一時 ID · 90 秒|플랫폼, 버전 및 임시 ID · 90초|Plattform, Version und Zufalls-ID · 90 s
Online by platform and version|按平台和版本查看在线人数|プラットフォームとバージョン別の人数|플랫폼 및 버전별 접속자|Online nach Plattform und Version
Unknown platform|未知平台|不明な環境|알 수 없는 플랫폼|Unbekannte Plattform
Choose platform|请选择平台|プラットフォームを選択|플랫폼 선택|Plattform auswählen
Platform|平台|プラットフォーム|플랫폼|Plattform
Feedback type|反馈类型|種類|유형|Art
Feature requests and bugs|功能申请与 Bug 反馈|機能リクエストと不具合報告|기능 요청 및 버그 신고|Funktionswünsche und Fehler
Report a bug|汇报 Bug|不具合を報告|버그 신고|Fehler melden
Feature request|功能申请|機能リクエスト|기능 요청|Funktionswunsch
Bug report|Bug 反馈|不具合報告|버그 신고|Fehlerbericht
What happened? How can we reproduce it?|出现了什么问题？如何复现？|何が起きましたか？再現手順は？|어떤 문제가 발생했나요? 재현 방법은 무엇인가요?|Was ist passiert? Wie lässt sich der Fehler reproduzieren?
Share online status|参与在线统计|オンライン集計に参加|접속 통계 참여|Online-Status teilen
Link scrolling|锁定左右滚动|スクロールを同期|스크롤 연동|Scrollen koppeln
Unlink scrolling|解除滚动锁定|スクロール同期を解除|스크롤 연동 해제|Scrollen entkoppeln
Quit when closing the main window|关闭主窗口时退出应用|メインウインドウを閉じると終了|메인 창을 닫으면 앱 종료|Beim Schließen des Hauptfensters beenden
Check for Updates…|检查更新…|アップデートを確認…|업데이트 확인…|Nach Updates suchen …
Could not check for updates.|无法检查更新，请稍后再试。|更新を確認できません。|업데이트를 확인할 수 없습니다.|Updateprüfung fehlgeschlagen.
LumenTex %@ is up to date.|LumenTex %@ 已是最新版本。|LumenTex %@ は最新です。|LumenTex %@은 최신 버전입니다.|LumenTex %@ ist aktuell.
LumenTex %@ is available|发现新版本 LumenTex %@|LumenTex %@ が利用可能です|LumenTex %@ 업데이트 가능|LumenTex %@ verfügbar
Current version %@|当前版本 %@|現在のバージョン %@|현재 버전 %@|Aktuelle Version %@
Release Notes|更新说明|リリースノート|릴리스 노트|Versionshinweise
View release|查看发布页|リリースを表示|릴리스 보기|Release anzeigen
Download update|下载更新|ダウンロード|업데이트 다운로드|Update laden
Save changes and finish active tasks before updating.|请先保存修改并完成当前任务，再检查更新。|変更を保存し、作業完了後に再確認してください。|변경 사항을 저장하고 작업을 완료한 후 다시 확인하세요.|Vor dem Update Änderungen sichern und Aufgaben abschließen.
Install LumenTex %@?|安装 LumenTex %@？|LumenTex %@ をインストールしますか？|LumenTex %@을 설치할까요?|LumenTex %@ installieren?
Verified GitHub download. The app will restart.|已校验 GitHub 安装包，应用将重新启动。|ダウンロードを検証しました。アプリを再起動します。|다운로드를 확인했습니다. 앱을 재시동합니다.|GitHub-Download geprüft. Die App startet neu.
Install and restart|安装并重启|インストールして再起動|설치 후 재시동|Installieren und neu starten
Automatic update unavailable.|无法自动更新。|自動更新できません。|자동 업데이트 불가.|Automatisches Update nicht möglich.
Download the release manually from GitHub.|请从 GitHub 手动下载。|GitHub から手動でダウンロードしてください。|GitHub에서 직접 다운로드하세요.|Bitte manuell von GitHub laden.
Later|稍后|あとで|나중에|Später
OK|好|OK|확인|OK
Cancel|取消|キャンセル|취소|Abbrechen
You have unsaved changes.|有未保存的更改。|未保存の変更があります。|저장하지 않은 변경 사항이 있습니다.|Ungesicherte Änderungen.
Do you want to save all modified files before leaving this project?|离开前要保存所有已修改文件吗？|変更したファイルをすべて保存しますか？|변경한 파일을 모두 저장할까요?|Alle geänderten Dateien sichern?
Discard Changes|放弃更改|変更を破棄|변경 사항 버리기|Änderungen verwerfen
MANUSCRIPT|稿件|原稿|원고|MANUSKRIPT
No Manuscript|未打开稿件|原稿なし|원고 없음|Kein Projekt
Files|文件|ファイル|파일|Dateien
Outline|大纲|目次|개요|Gliederung
FILES|文件|ファイル|파일|DATEIEN
OUTLINE|大纲|目次|개요|GLIEDERUNG
DOCUMENT OUTLINE|文档大纲|文書の目次|문서 개요|GLIEDERUNG
Show / hide build files|显示或隐藏编译文件|生成ファイルを切替|빌드 파일 전환|Hilfsdateien umschalten
Show / Hide .aux, .log, and build files|显示或隐藏辅助文件和日志|補助ファイルとログを切替|보조 파일 및 로그 전환|Hilfsdateien und Logs umschalten
New File in Project|在项目中新建文件|新規ファイル|프로젝트에 새 파일|Neue Projektdatei
Refresh Project Tree|刷新项目树|ツリーを更新|프로젝트 트리 새로 고침|Projektbaum aktualisieren
Project Files|项目文件|プロジェクトファイル|프로젝트 파일|Projektdateien
Set as Main .tex File|设为主 TeX 文件|メインファイルに設定|기본 TeX 파일로 설정|Als Hauptdatei festlegen
Set as REF|设为 REF|REF に設定|REF로 설정|Als REF festlegen
Set as FIG|设为 FIG|FIG に設定|FIG로 설정|Als FIG festlegen
New File Here…|在此新建文件…|ここにファイルを作成…|여기에 새 파일…|Hier Datei erstellen …
Reveal in Finder|在访达中显示|Finder に表示|Finder에서 보기|Im Finder zeigen
Project files|项目文件|プロジェクトファイル|프로젝트 파일|Projektdateien
Document outline|文档大纲|目次|문서 개요|Gliederung
No sections|无章节|セクションなし|섹션 없음|Keine Abschnitte
New file|新建文件|新規ファイル|새 파일|Neue Datei
Refresh project|刷新项目|プロジェクト更新|프로젝트 새로 고침|Projekt aktualisieren
Choose…|选择…|選択…|선택…|Auswählen …
Files  /  Outline|文件 / 大纲|ファイル / 目次|파일 / 개요|Dateien / Gliederung
Build Cache (aux/log)|编译缓存 (aux/log)|ビルドキャッシュ|빌드 캐시|Build-Cache
Detect %@ from Main|根据主文件识别 %@|メインから %@ を検出|기본 파일에서 %@ 감지|%@ aus Hauptdatei erkennen
Reset %@ to Automatic|恢复自动识别 %@|%@ を自動に戻す|%@ 자동 감지로 복원|%@ automatisch erkennen
Right-click to edit|右键编辑|右クリックで編集|우클릭하여 편집|Rechtsklick zum Bearbeiten
Toggle Project Sidebar (⇧⌘L)|切换侧边栏 (⇧⌘L)|サイドバー切替 (⇧⌘L)|사이드바 전환 (⇧⌘L)|Seitenleiste (⇧⌘L)
Open LaTeX Project Folder (⌘O)|打开项目 (⌘O)|プロジェクトを開く (⌘O)|프로젝트 열기 (⌘O)|Projekt öffnen (⌘O)
Select Main .tex File to Compile|选择主 TeX 文件|メインファイルを選択|기본 TeX 파일 선택|Hauptdatei auswählen
Select LaTeX Compiler Engine|选择编译引擎|コンパイラを選択|컴파일러 선택|Compiler auswählen
Clean Residual Build Files (.aux, .log, .fdb_latexmk, cache) (⇧⌘K)|清理编译残留和缓存 (⇧⌘K)|生成物とキャッシュを消去 (⇧⌘K)|빌드 파일 및 캐시 정리 (⇧⌘K)|Hilfsdateien entfernen (⇧⌘K)
Switch the entire window between light and dark|切换浅色与深色|ライトとダークを切替|밝기 모드 전환|Hell und dunkel wechseln
Math Symbols & LaTeX Snippets (⌥⌘I)|数学符号与代码片段 (⌥⌘I)|記号とスニペット (⌥⌘I)|수학 기호 및 코드 조각 (⌥⌘I)|Mathe und Vorlagen (⌥⌘I)
No project open|未打开项目|プロジェクトなし|열린 프로젝트 없음|Kein Projekt
Ready|就绪|準備完了|준비됨|Bereit
LaTeX-aware word count (selection & whole paper)|选区与全文字数|選択範囲と全文の語数|선택 영역 및 전체 단어 수|Wörter in Auswahl und Dokument
No .tex|无主文件|未選択|미선택|Keine .tex
Editorial Studio — Themes, Typography & Tools|主题、字体与工具|テーマ・書体・ツール|테마, 글꼴 및 도구|Design, Schrift und Werkzeuge
Plain Text|纯文本|標準テキスト|일반 텍스트|Klartext
Project|项目|プロジェクト|프로젝트|Projekt
Studio|工作台|スタジオ|스튜디오|Studio
Choose a LaTeX project folder (supports iCloud Drive & Google Drive) or a .tex file.|选择 LaTeX 项目文件夹或 .tex 文件。|プロジェクトフォルダか .tex ファイルを選択してください。|프로젝트 폴더나 .tex 파일을 선택하세요.|Projektordner oder .tex-Datei auswählen.
Open|打开|開く|열기|Öffnen
Stop the build before switching projects|请先停止编译再切换项目|ビルドを停止してください|빌드를 먼저 중지하세요|Zuerst Kompilierung stoppen
Saved changes|已保存修改|変更を保存|변경 사항 저장됨|Änderungen gesichert
☁ iCloud Shadow Build|☁ iCloud 隔离编译|☁ iCloud 分離ビルド|☁ iCloud 격리 빌드|☁ iCloud lokal
☁ Cloud Drive Shadow Build|☁ 云盘隔离编译|☁ クラウド分離ビルド|☁ 클라우드 격리 빌드|☁ Cloud lokal
🛡 Safe Shadow Build|🛡 安全隔离编译|🛡 分離ビルド|🛡 격리 빌드|🛡 Sicherer Build
Shadow Build|隔离编译|分離ビルド|격리 빌드|Lokaler Build
Project opened|已打开项目|プロジェクトを開きました|프로젝트 열림|Projekt geöffnet
No .tex file selected|未选择 .tex 文件|.tex 未選択|.tex 파일 미선택|Keine .tex-Datei
Build stopped — save failed|保存失败，已停止编译|保存失敗で停止|저장 실패로 빌드 중지|Speichern fehlgeschlagen
No failed build PDF available|没有可预览的失败 PDF|表示可能な PDF なし|미리 볼 PDF 없음|Kein PDF verfügbar
Clean|清理|消去|정리|Bereinigen
Cleaned shadow build cache — ready to recompile|已清理缓存，可重新编译|キャッシュ消去済み|캐시 정리 완료|Cache geleert
Already clean (no residual build files found)|无需清理|残存ファイルなし|잔여 파일 없음|Keine Hilfsdateien
SyncTeX needs a successful build|请先成功编译一次|先にコンパイルしてください|먼저 컴파일하세요|Zuerst kompilieren
SyncTeX unavailable (compile first)|请先编译再使用 SyncTeX|先にコンパイルしてください|먼저 컴파일하세요|Zuerst kompilieren
Package install failed (check Build Log)|安装失败，请查看日志|導入失敗。ログを確認|설치 실패. 로그 확인|Installation fehlgeschlagen
SyncTeX inverse search unavailable (compile first)|请先编译再反向搜索|逆検索にはビルドが必要です|역검색 전에 컴파일하세요|Zuerst kompilieren
Updated saved files · Recompile to refresh the PDF|文件已更新，重新编译以刷新 PDF|再コンパイルで PDF を更新|다시 컴파일해 PDF 갱신|Für neues PDF erneut kompilieren
Ln %@, Col %@|第 %@ 行，第 %@ 列|%@ 行 %@ 列|%@행 %@열|Z. %@, Sp. %@
Selection: %@ words|选区 %@ 词|選択 %@ 語|선택 %@단어|Auswahl %@ Wörter
Paper: %@ words|全文 %@ 词|全文 %@ 語|전체 %@단어|Gesamt %@ Wörter
File: %@|文件 %@|ファイル %@|파일 %@|Datei %@
Saved %@|已保存 %@|%@ を保存|%@ 저장됨|%@ gesichert
Reloaded %@ (updated on disk)|已重新载入 %@|%@ を再読込|%@ 다시 로드|%@ neu geladen
Compiling with %@...|正在用 %@ 编译…|%@ でコンパイル中…|%@ 컴파일 중…|Kompiliere mit %@ …
Built in %.1fs|编译完成 %.1f 秒|完了 %.1f 秒|완료 %.1f초|Fertig in %.1f s
Built in %.1fs (%d warning%@)|编译完成 %.1f 秒（%d 条警告）|完了 %.1f 秒（警告 %d 件）|완료 %.1f초 (경고 %d개)|Fertig in %.1f s (%d Warnungen)
Build failed — see build log|编译失败，请查看日志|失敗。ログを確認|실패. 로그 확인|Fehler, siehe Protokoll
Build failed (%d error%@)|编译失败（%d 个错误）|失敗（エラー %d 件）|실패 (오류 %d개)|Fehlgeschlagen (%d Fehler)
Compile Manuscript (⌘B)|编译稿件 (⌘B)|コンパイル (⌘B)|컴파일 (⌘B)|Kompilieren (⌘B)
Compile|编译|コンパイル|컴파일|Bauen
Stop|停止|停止|중지|Stopp
Find in file (⌘F)...|在文件中查找 (⌘F)…|ファイル内を検索 (⌘F)…|파일에서 찾기 (⌘F)…|In Datei suchen (⌘F) …
Open a Manuscript|打开稿件|原稿を開く|원고 열기|Manuskript öffnen
Choose a LaTeX project folder (⌘O) or select a source file from the sidebar.|按 ⌘O 打开项目，或从侧边栏选择源文件。|⌘O でプロジェクトを開くか、サイドバーでファイルを選択。|⌘O로 프로젝트를 열거나 사이드바에서 파일을 선택하세요.|Projekt öffnen (⌘O) oder Datei in der Seitenleiste wählen.
Issues|问题|問題|문제|Probleme
Build Log|编译日志|ログ|빌드 로그|Protokoll
Install Missing Package|安装缺失包|不足パッケージを導入|누락 패키지 설치|Paket installieren
Hide Log|隐藏日志|ログを隠す|로그 숨기기|Protokoll ausblenden
File : Line|文件与行号|ファイルと行|파일 및 줄|Datei und Zeile
Message|消息|メッセージ|메시지|Meldung
Create New File|新建文件|ファイルを作成|새 파일 만들기|Datei erstellen
Your changes will be lost if you close without saving.|不保存就关闭将丢失修改。|保存せずに閉じると変更は失われます。|저장하지 않으면 변경 사항이 사라집니다.|Ungesicherte Änderungen gehen verloren.
Don't Save|不保存|保存しない|저장 안 함|Nicht sichern
Close the destination tab before replacing it.|替换前请关闭目标标签页。|先に対象のタブを閉じてください。|대상 탭을 먼저 닫으세요.|Zieltab zuerst schließen.
The file has changed on disk.|文件已在磁盘上发生变化。|ディスク上で変更されました。|디스크의 파일이 변경되었습니다.|Datei auf dem Datenträger geändert.
Your edits are still open. Use Save As to keep a separate copy, or reload the disk version.|编辑内容仍保留。请另存副本，或重新加载磁盘版本。|別名で保存するか、ディスクから再読込してください。|다른 이름으로 저장하거나 디스크에서 다시 불러오세요.|Kopie sichern oder Datei neu laden.
This file has unsaved edits in LumenTex and a newer version was saved on disk. Reloading will replace your unsaved changes.|磁盘上有新版本。重新载入会覆盖尚未保存的修改。|再読込すると未保存の変更は失われます。|다시 읽으면 저장하지 않은 변경 사항이 사라집니다.|Neuladen ersetzt ungesicherte Änderungen durch die neuere Datei.
Keep My Changes|保留我的修改|変更を保持|내 변경 유지|Änderungen behalten
Reload from Disk|从磁盘重新载入|再読込|다시 읽기|Neu laden
Installing via tlmgr...|正在用 tlmgr 安装…|tlmgr で導入中…|tlmgr로 설치 중…|Installiere mit tlmgr …
Go to Line|跳转到行|行へ移動|줄로 이동|Gehe zu Zeile
Enter a line number:|输入行号|行番号を入力|줄 번호 입력|Zeilennummer eingeben
Go|跳转|移動|이동|Los
No TeX compiler found for equation preview.|未找到可用于预览公式的 TeX 编译器。|数式用の TeX コンパイラがありません。|수식 미리보기용 TeX 컴파일러가 없습니다.|Kein TeX-Compiler für die Formelvorschau gefunden.
Equation preview unavailable. Check the build log.|无法预览此公式，请查看编译日志。|数式を表示できません。ログを確認してください。|수식 미리보기 불가. 빌드 로그를 확인하세요.|Keine Formelvorschau. Bitte Protokoll prüfen.
Missing preview dependency: %@|公式预览缺少 %@|プレビューに %@ が必要です|미리보기에 %@ 필요|Für die Vorschau fehlt %@
Unknown command in preview: %@|预览无法识别命令 %@|未定義のコマンド %@|알 수 없는 명령 %@|Unbekannter Befehl in der Vorschau %@
Unknown command in equation preview.|预览中有未定义的命令。|未定義のコマンドがあります。|정의되지 않은 명령이 있습니다.|Unbekannter Befehl in der Formelvorschau.
Select an equation or place the cursor inside it.|请选中公式或将光标放入公式。|数式を選択するか、数式内にカーソルを置いてください。|수식을 선택하거나 수식 안에 커서를 놓으세요.|Formel auswählen oder Cursor in die Formel setzen.
Loading reference…|正在加载引用…|参照を読み込み中…|참조 불러오는 중…|Verweis wird geladen …
Duplicate label: %@|标签重复：%@|ラベル重複：%@|중복 레이블 %@|Doppeltes Label %@
Label not found: %@|未找到标签：%@|ラベルがありません：%@|레이블 없음 %@|Label nicht gefunden %@
Image not found in project: %@|项目内未找到图片：%@|画像がありません：%@|프로젝트 이미지 없음 %@|Bild fehlt im Projekt %@
Reference scan limit reached.|引用扫描超出限制。|参照検索の上限です。|검색 한도 초과.|Suchlimit erreicht.
Rendering equation...|正在渲染公式…|数式を描画中…|수식 렌더링 중…|Formel wird gerendert …
Replace|替换|置換|바꾸기|Ersetzen
All|全部|すべて|전체|Alle
Regex timed out|正则超时|検索時間超過|검색 시간 초과|Zeitlimit erreicht
Replace all in current file|替换当前文件中的全部匹配项|現在のファイル内をすべて置換|현재 파일 모두 바꾸기|Alle in der aktuellen Datei ersetzen
Side by side · click again to swap|左右布局 · 再点交换左右|左右に並べる・再クリックで入れ替え|좌우 배치 · 다시 눌러 전환|Nebeneinander · erneut klicken zum Tauschen
Stack vertically · click again to swap|上下布局 · 再点交换上下|上下に並べる・再クリックで入れ替え|상하 배치 · 다시 눌러 전환|Übereinander · erneut klicken zum Tauschen
Whole word|全词匹配|単語単位|단어 단위|Ganzes Wort
Preserve case|保留原词大小写|大文字と小文字を保持|대소문자 유지|Schreibweise beibehalten
Project…|项目…|プロジェクト…|프로젝트…|Projekt …
Find and replace in project|在项目中查找和替换|プロジェクト内を検索・置換|프로젝트에서 찾기 및 바꾸기|Im Projekt suchen und ersetzen
Invalid group|无效捕获组|無効なグループ|잘못된 그룹|Ungültige Gruppe
Invalid regex|正则无效|無効な正規表現|잘못된 정규식|Ungültiger Ausdruck
Too many matches|匹配项过多|一致数が多すぎます|일치 항목이 너무 많음|Zu viele Treffer
Source changed. Search again.|源码已变动，请重新查找。|ソースが変更されました。再検索してください。|소스 변경됨. 다시 검색하세요.|Quelle geändert. Erneut suchen.
Regex groups: $1, $2 · $$ = $|正则捕获组 $1、$2，$$ 表示 $|正規表現グループ $1、$2 · $$ = $|정규식 그룹 $1, $2 · $$ = $|Gruppen $1, $2 · $$ = $
Project · %@ matches in %@ files|项目 · %@ 处匹配，涉及 %@ 个文件|プロジェクト · %@ 件、%@ ファイル|프로젝트 · %@개 일치, 파일 %@개|Projekt · %@ Treffer in %@ Dateien
Only checked matches will change. Save All writes the changes to disk.|只替换勾选项。点击行号可跳转，全部保存后才写入磁盘。|選択した箇所のみ置換します。すべて保存で書き込みます。|선택 항목만 바꿉니다. 모두 저장하면 디스크에 기록됩니다.|Nur markierte Treffer werden ersetzt. Erst „Alle sichern“ schreibt die Änderungen.
Replace selected|替换所选|選択項目を置換|선택 항목 바꾸기|Auswahl ersetzen
Select all|全选|すべて選択|모두 선택|Alle auswählen
Case Sensitive|区分大小写|大文字と小文字を区別|대소문자 구분|Groß-/Kleinschreibung
Regular Expression|正则表达式|正規表現|정규식|Regulärer Ausdruck
Previous Match (⇧⌘G)|上一个 (⇧⌘G)|前へ (⇧⌘G)|이전 (⇧⌘G)|Zurück (⇧⌘G)
Next Match (⌘G)|下一个 (⌘G)|次へ (⌘G)|다음 (⌘G)|Weiter (⌘G)
Close (Esc)|关闭 (Esc)|閉じる (Esc)|닫기 (Esc)|Schließen (Esc)
Replace with...|替换为…|置換後…|바꿀 내용…|Ersetzen durch …
No matches|无匹配|一致なし|일치 없음|Keine Treffer
Find in PDF (⌘F)...|在 PDF 中查找 (⌘F)…|PDF 内を検索 (⌘F)…|PDF에서 찾기 (⌘F)…|In PDF suchen (⌘F) …
No PDF|无 PDF|PDF なし|PDF 없음|Kein PDF
⌘-Click → Source|⌘ 单击 → 源码|⌘ クリック → ソース|⌘ 클릭 → 소스|⌘ Klick → Quelle
PDF Preview|PDF 预览|PDF プレビュー|PDF 미리보기|PDF-Vorschau
Press ⌘B to typeset your manuscript, or click any PDF or figure in the sidebar.|按 ⌘B 编译，或在侧边栏选择 PDF 或图片。|⌘B で組版するか、PDF や図を選択。|⌘B로 컴파일하거나 PDF 또는 그림을 선택하세요.|Mit ⌘B kompilieren oder PDF bzw. Abbildung auswählen.
Compiled PDF|编译结果|出力 PDF|결과 PDF|Ausgabe-PDF
Return to previous reading position|返回上次阅读位置|前の閲覧位置に戻る|이전 읽기 위치로 돌아가기|Zur letzten Leseposition zurückkehren
Previous Page|上一页|前のページ|이전 페이지|Vorige Seite
Next Page|下一页|次のページ|다음 페이지|Nächste Seite
Zoom Out (⌘-)|缩小 (⌘-)|縮小 (⌘-)|축소 (⌘-)|Verkleinern (⌘-)
Zoom In (⌘+)|放大 (⌘+)|拡大 (⌘+)|확대 (⌘+)|Vergrößern (⌘+)
Fit Width|适合宽度|幅に合わせる|너비 맞춤|Breite anpassen
Search PDF (⌘F)|搜索 PDF (⌘F)|PDF 検索 (⌘F)|PDF 검색 (⌘F)|PDF suchen (⌘F)
SVG Figure|SVG 图片|SVG 図|SVG 그림|SVG-Bild
Fit|适应|合わせる|맞춤|Einpassen
Cannot Preview Figure|无法预览图片|図を表示できません|그림 미리보기 불가|Keine Bildvorschau
Review|审阅|レビュー|검토|Prüfen
History|历史|履歴|기록|Verlauf
PDF comparison|PDF 对比|PDF 比較|PDF 비교|PDF-Vergleich
References|参考文献|文献|참고 문헌|Literatur
Inspector|论文检查|検査|검사|Analyse
Soft wrap long lines|自动换行|折り返し|자동 줄 바꿈|Zeilen umbrechen
Auto-compile on save and external changes|保存或外部修改后自动编译|保存時と外部変更時に自動コンパイル|저장 및 외부 변경 시 자동 컴파일|Bei Sicherung und externen Änderungen kompilieren
LaTeX-aware spell check (ignores commands, math & citations)|拼写检查（忽略命令、公式和引用）|スペルチェック（命令・数式・引用を除く）|맞춤법 검사 (명령, 수식, 인용 제외)|Rechtschreibung ohne Befehle, Formeln und Zitate
LumenTex Settings|LumenTex 设置|LumenTex 設定|LumenTex 설정|LumenTex-Einstellungen
Custom TeX Binary Directory (optional):|自定义 TeX 工具目录（可选）|TeX ツールの場所（任意）|TeX 실행 파일 경로 (선택)|TeX-Programmordner (optional)
Browse...|浏览…|参照…|찾아보기…|Wählen …
Rescan|重新扫描|再検索|다시 검색|Neu suchen
Detected TeX Toolchain:|检测到的 TeX 工具|検出した TeX ツール|감지된 TeX 도구|Gefundene TeX-Programme
Tool|工具|ツール|도구|Werkzeug
Status|状态|状態|상태|Status
Resolved Path|实际路径|パス|경로|Pfad
Default Compiler Engine:|默认编译引擎|既定のコンパイラ|기본 컴파일러|Standard-Compiler
Editor Theme:|编辑器主题|テーマ|편집기 테마|Editor-Design
Editor Font:|编辑器字体|エディタ書体|편집기 글꼴|Editor-Schrift
Interface Font:|界面字体|画面の書体|화면 글꼴|UI-Schrift
Select TeX Bin Directory|选择 TeX 工具目录|TeX フォルダを選択|TeX 폴더 선택|TeX-Ordner auswählen
● Found|● 已找到|● 検出|● 확인됨|● Gefunden
● Built-in|● 内置|● 内蔵|● 내장|● Integriert
○ Optional|○ 可选|○ 任意|○ 선택|○ Optional
○ Missing|○ 缺失|○ 不足|○ 없음|○ Fehlt
Not found in search paths|搜索路径中未找到|パスにありません|경로에서 찾을 수 없음|Nicht im Suchpfad
Using LumenTex built-in SyncTeX (optional CLI: tlmgr install synctex)|使用内置 SyncTeX|内蔵 SyncTeX|내장 SyncTeX|Integriertes SyncTeX
Optional alternative engine (not needed with TeX Live)|可选引擎，TeX Live 无需安装|代替エンジン（TeX Live では不要）|선택 엔진 (TeX Live는 불필요)|Optional bei TeX Live
Shadow Build Mode is always active: projects in iCloud Drive (com~apple~CloudDocs) and Google Drive are compiled cleanly in a local ASCII cache folder, copying only the resulting PDF back to your project folder.|始终在本地缓存中隔离编译。使用 iCloud 云盘或 Google 云端硬盘时，仅将生成的 PDF 复制回项目。|常にローカルキャッシュでビルドし、生成された PDF のみプロジェクトに戻します。|로컬 캐시에서 빌드하고 PDF만 프로젝트에 복사합니다.|Lokaler Build im Cache. Nur das PDF wird in den Projektordner zurückkopiert.
Auto Theme|自动主题|自動テーマ|자동 테마|Automatisch
Auto|自动|自動|자동|Auto
Editorial Serif|衬线体|明朝体|명조체|Serifen
Apple Sans|无衬线体|ゴシック体|고딕체|Sans
Editorial Studio|外观设置|外観|모양|Darstellung
THEMES & TYPOGRAPHY|主题与字体|テーマと書体|테마 및 글꼴|DESIGN UND SCHRIFT
Auto (macOS)|跟随系统|システム|시스템|System
LIGHT EDITIONS|浅色主题|ライト|밝은 테마|HELL
DARK EDITIONS|深色主题|ダーク|어두운 테마|DUNKEL
Interface|界面|画面|화면|Oberfläche
Sync PDF|同步 PDF|PDF 同期|PDF 동기화|PDF-Sync
Settings…|设置…|設定…|설정…|Einstellungen …
Greek|希腊字母|ギリシャ|그리스 문자|Griechisch
Math|数学|数学|수학|Mathe
Snippets|代码片段|コード|코드 조각|Vorlagen
Figure|插图|図|그림|Abbildung
Table (booktabs)|表格 (booktabs)|表 (booktabs)|표 (booktabs)|Tabelle (booktabs)
Equation|公式|数式|수식|Formel
Align (Multi-line Math)|多行对齐|複数行数式|여러 줄 수식|Mehrzeilige Formel
Two-Column Subfigures|双列子图|二段組の図|두 열 그림|Teilabbildungen
Itemize (Bullet List)|无序列表|箇条書き|글머리표|Aufzählung
Matrix (bmatrix)|矩阵|行列|행렬|Matrix
Theorem & Proof|定理与证明|定理と証明|정리와 증명|Satz und Beweis
No Spelling Suggestions|无拼写建议|候補なし|제안 없음|Keine Vorschläge
Source for this request|本次请求的源码|送信するソース|전송할 소스|Quelltext dieser Anfrage
Done|完成|完了|완료|Fertig
The prompt also includes your instruction and the existing Codex conversation context.|请求还会包含你的指令和现有对话上下文。|指示と既存の会話も含まれます。|요청과 기존 대화 문맥도 포함됩니다.|Anweisung und bisheriger Chat werden einbezogen.
Connect conversation|连接对话|会話を接続|대화 연결|Chat verbinden
Back|返回|戻る|뒤로|Zurück
Mode|模式|モード|모드|Modus
Continue|继续|続ける|계속|Fortsetzen
Branch|分支|分岐|분기|Abzweigen
Continue appends your request to the original conversation. Use an idle thread. Its read-only settings may carry over.|继续向原对话发送请求。请选择空闲对话，可能沿用只读设置。|元の会話に追加します。待機中の会話を選択してください。読み取り専用設定が引き継がれる場合があります。|기존 대화에 추가합니다. 유휴 대화를 선택하세요. 읽기 전용 설정이 유지될 수 있습니다.|Fügt die Anfrage einem inaktiven Chat hinzu. Schreibschutz kann übernommen werden.
Branch copies the existing context once, then keeps using the new conversation.|复制一次上下文，之后在新对话中继续。|文脈を一度コピーし、新しい会話で続けます。|문맥을 복사한 후 새 대화에서 계속합니다.|Kopiert den Kontext einmal und setzt einen neuen Chat fort.
Search conversations or paste an ID|搜索对话或粘贴 ID|会話を検索、または ID を入力|대화 검색 또는 ID 붙여넣기|Chat suchen oder ID einfügen
Search|搜索|検索|검색|Suchen
Busy|忙碌|処理中|사용 중|Belegt
Load more|加载更多|さらに表示|더 보기|Mehr laden
No matching conversations.|没有匹配的对话。|一致する会話なし。|일치하는 대화 없음.|Kein passender Chat.
Remember for this project|为此项目记住选择|このプロジェクトに保存|프로젝트에 저장|Für Projekt merken
Choose CLI…|选择 CLI…|CLI を選択…|CLI 선택…|CLI wählen …
Select a Codex executable|选择 Codex 可执行文件|Codex を選択|Codex 실행 파일 선택|Codex auswählen
Unlink|断开|解除|연결 해제|Trennen
New conversation|新对话|新しい会話|새 대화|Neuer Chat
Choose a conversation|选择对话|会話を選択|대화 선택|Chat auswählen
Use the current editor selection|使用当前选区|選択範囲を使用|현재 선택 사용|Auswahl verwenden
Scope|范围|範囲|범위|Bereich
Selection|选区|選択範囲|선택 영역|Auswahl
Paragraph|段落|段落|단락|Absatz
Section|章节|節|섹션|Abschnitt
Whole paper|全文|全文|전체 논문|Gesamter Text
Inspect exactly which source text will be sent|预览将发送的源码|送信内容の確認|전송 내용 확인|Gesendeten Text prüfen
This conversation is in use. Nothing was sent. Retry when it is free or send in a new branch with the same context.|对话正被占用，消息未发送。可以稍后重试，或在保留上下文的新分支中发送。|会話は使用中で、未送信です。後で再試行するか、文脈を引き継いだ分岐で送信してください。|대화 사용 중으로 전송하지 않았습니다. 나중에 다시 시도하거나 문맥을 유지한 새 분기에서 보내세요.|Chat belegt. Nichts gesendet. Später erneut versuchen oder mit demselben Kontext in einem neuen Zweig senden.
This conversation is busy. Nothing was sent.|对话正忙，消息未发送。|会話は使用中です。未送信です。|대화 사용 중. 메시지를 보내지 않았습니다.|Chat belegt. Nichts gesendet.
Branch and send|新建分支并发送|分岐して送信|분기하여 보내기|Abzweigen und senden
Retry   ⌘↩|重试   ⌘↩|再試行   ⌘↩|재시도   ⌘↩|Erneut   ⌘↩
%@ sources|%@ 个源文件|%@ ファイル|소스 %@개|%@ Dateien
%@ characters|%@ 个字符|%@ 文字|%@자|%@ Zeichen
Waiting for the other client to release this conversation. Your draft will not be sent automatically.|正在等待其他客户端释放对话。草稿不会自动发送。|接続の解放待ちです。下書きは自動送信されません。|다른 앱의 연결 해제를 기다립니다. 초안은 자동 전송되지 않습니다.|Warte auf Freigabe. Der Entwurf wird nicht automatisch gesendet.
The linked conversation is unavailable. Choose another conversation.|绑定的对话已不可用，请重新选择。|接続した会話が見つかりません。別の会話を選んでください。|연결된 대화를 찾을 수 없습니다. 다른 대화를 선택하세요.|Der verknüpfte Chat ist nicht verfügbar. Bitte neu auswählen.
This branch is unavailable. Reconnect to the original conversation? Your draft will not be sent.|当前分支不可用。可重新连接原对话，草稿不会自动发送。|分岐が見つかりません。元の会話に接続できます。下書きは送信されません。|분기를 찾을 수 없습니다. 원래 대화에 다시 연결해도 초안은 전송되지 않습니다.|Zweig nicht verfügbar. Zum ursprünglichen Chat zurückkehren? Der Entwurf wird nicht gesendet.
This model does not support that reasoning effort. Reconnect and choose another level.|当前模型不支持此推理强度，请重连后重新选择。|この推論レベルは未対応です。再接続して選び直してください。|지원되지 않는 추론 수준입니다. 다시 연결하고 선택하세요.|Diese Denkstufe ist nicht verfügbar. Neu verbinden und wählen.
Reconnect original|重新连接原对话|元の会話に再接続|원래 대화에 다시 연결|Zum ursprünglichen Chat
Conversation handoff|对话交接|会話の引き継ぎ|대화 인계|Chat übernehmen
One-click handoff|一键接管|自動で引き継ぐ|원클릭 인계|Direkt übernehmen
Manual handoff|手动接管|手動で引き継ぐ|수동 인계|Manuell übernehmen
Retry restoration|重试恢复|復元を再試行|복원 재시도|Erneut wiederherstellen
Allow one-click handoff?|允许一键接管？|自動で引き継ぎますか？|원클릭 인계를 허용할까요?|Direkte Übernahme erlauben?
On your click, LumenTex opens the linked ChatGPT conversation, copies its deep link to the clipboard to verify the ID, then archives and restores it. This may change its sidebar position. Your draft is not sent.|点击后，LumenTex 会打开已绑定的 ChatGPT 对话，将对话链接复制到剪贴板以核对 ID，再归档并恢复。侧栏位置可能变化。不会发送草稿。|ChatGPT で会話を開き、リンクをクリップボードにコピーして ID を照合し、アーカイブ後に復元します。表示位置が変わる場合があります。下書きは送信しません。|연결된 대화를 열고 링크를 클립보드에 복사해 ID를 확인한 뒤 보관하고 복원합니다. 위치가 바뀔 수 있으며 초안은 보내지 않습니다.|LumenTex öffnet den Chat, kopiert den Link zur ID-Prüfung in die Zwischenablage, archiviert den Chat und stellt ihn wieder her. Die Position kann sich ändern. Der Entwurf wird nicht gesendet.
Enable LumenTex in Privacy & Security → Accessibility, then retry. Manual handoff needs no permission.|请在「隐私与安全性 → 辅助功能」允许 LumenTex 后重试。手动接管无需授权。|「プライバシーとセキュリティ → アクセシビリティ」で許可してください。手動なら許可は不要です。|개인정보 보호 및 보안 → 손쉬운 사용에서 허용하세요. 수동 모드는 권한이 필요 없습니다.|LumenTex unter Datenschutz und Sicherheit → Bedienungshilfen erlauben. Manuell ist keine Freigabe nötig.
Verify the active chat link with Accessibility before archiving.|通过辅助功能核对当前对话链接，再归档并恢复。|会話のリンクを確認してからアーカイブします。|대화 링크를 확인한 후 보관합니다.|Chat-Link vor dem Archivieren über Bedienungshilfen prüfen.
Open the linked chat and archive it with ⇧⌘A.|打开已绑定的对话，核对后按 ⇧⌘A 归档。|会話を確認して ⇧⌘A でアーカイブします。|대화를 확인하고 ⇧⌘A로 보관하세요.|Verknüpften Chat öffnen und mit ⇧⌘A archivieren.
Checking conversation and related threads…|正在核对对话及下属会话…|会話と関連スレッドを確認中…|대화 및 하위 스레드 확인 중…|Chat und Unterhaltungen werden geprüft …
Open the official ChatGPT desktop app first.|请先打开官方 ChatGPT 桌面应用。|公式 ChatGPT デスクトップアプリを開いてください。|공식 ChatGPT 데스크톱 앱을 먼저 여세요.|Zuerst die offizielle ChatGPT-App öffnen.
Could not verify this conversation. Handoff stopped.|无法核对对话，已停止接管。|会話を確認できず、引き継ぎを停止しました。|대화를 확인할 수 없어 인계를 중지했습니다.|Chat nicht verifizierbar. Übernahme gestoppt.
Wait for the current Codex turn to finish before handing off.|请等当前任务结束后再接管。|現在の処理が終わるまでお待ちください。|현재 작업 완료 후 다시 시도하세요.|Bitte zuerst den laufenden Auftrag abschließen.
This conversation has related threads or a managed worktree. Handoff stopped.|此对话有关联会话或托管工作树，已停止接管。|関連スレッドまたは管理対象のワークツリーがあり、引き継ぎを停止しました。|관련 대화 또는 관리 작업 트리가 있어 중지했습니다.|Übernahme wegen verknüpfter Chats oder verwaltetem Worktree gestoppt.
No archive was detected for this conversation. Nothing was sent.|未检测到目标对话归档。草稿未发送。|対象の会話はアーカイブされていません。未送信です。|대상 대화의 보관이 감지되지 않았습니다. 미전송 상태입니다.|Keine Archivierung dieses Chats erkannt. Nichts gesendet.
Could not confirm restoration. Check Archived Chats or retry restoration.|未能确认恢复。请重试恢复，或检查 ChatGPT 已归档的对话。|復元を確認できません。再試行するかアーカイブを確認してください。|복원 여부를 확인하지 못했습니다. 보관함을 확인하거나 다시 시도하세요.|Wiederherstellung nicht bestätigt. Archiv prüfen oder erneut versuchen.
Handoff cancelled. Nothing was sent.|已取消接管，草稿未发送。|引き継ぎを中止しました。未送信です。|인계 취소됨. 전송되지 않았습니다.|Übernahme abgebrochen. Nichts gesendet.
Waiting for ChatGPT to archive %@. Confirm there if prompted.|正在等待 ChatGPT 归档「%@」。如有提示，请在桌面端确认。|「%@」のアーカイブを待機中。必要なら ChatGPT で確認してください。|ChatGPT에서 %@ 보관 대기 중입니다. 메시지가 나타나면 확인하세요.|Warte auf Archivierung von „%@“. Falls nötig in ChatGPT bestätigen.
Check that ChatGPT shows %@, then press ⇧⌘A once. LumenTex will restore only this conversation.|请核对 ChatGPT 当前对话为「%@」，再按一次 ⇧⌘A 归档。LumenTex 只会恢复这条对话。|ChatGPT で「%@」を確認後、⇧⌘A でアーカイブしてください。この会話だけを復元します。|ChatGPT에서 %@ 대화를 확인한 후 ⇧⌘A를 한 번 누르세요. 이 대화만 복원됩니다.|In ChatGPT „%@“ prüfen und einmal ⇧⌘A drücken. Nur dieser Chat wird wiederhergestellt.
Restoring the same conversation…|正在恢复并接管原对话…|元の会話を復元中…|원래 대화 복원 중…|Ursprünglichen Chat wiederherstellen …
Connected. Closing this panel keeps the connection. Click the green status to release it.|已接管。关闭小窗后保持连接，点击绿色状态即可交还。|接続済み。パネルを閉じても接続を維持します。緑の表示をクリックして解除します。|연결됨. 창을 닫아도 연결을 유지합니다. 초록색 상태를 클릭해 해제하세요.|Verbunden. Die Verbindung bleibt beim Schließen des Panels bestehen. Zum Freigeben auf den grünen Status klicken.
LumenTex connected|LumenTex 已接管|LumenTex 接続中|LumenTex 연결됨|LumenTex verbunden
Release this conversation for the desktop app|释放写入权，让桌面端使用此对话|接続を解除してデスクトップアプリで使う|데스크톱 앱을 위해 연결 해제|Chat für Desktop-App freigeben
Stop waiting|停止等待|待機を停止|대기 중지|Warten beenden
Connect|接管对话|接続|연결|Verbinden
Reasoning|推理强度|推論|추론|Denkaufwand
Choose reasoning effort for the next message and follow-ups|选择下一条消息及后续对话的推理强度|次のメッセージ以降の推論レベル|다음 메시지부터 적용할 추론 수준|Denkaufwand für die nächsten Nachrichten
Minimal|最低|最小|최소|Minimal
None|无|なし|없음|Keine
Low|低|低|낮음|Niedrig
Medium|中|中|중간|Mittel
High|高|高|높음|Hoch
Extra high|极高|非常に高い|매우 높음|Sehr hoch
Max|最大|最大|최대|Maximal
Ultra|超高|超高|초고|Ultra
Persistent|持续|持続|지속|Ausdauernd
Connecting to Codex…|正在连接 Codex…|Codex に接続中…|Codex 연결 중…|Verbinde mit Codex …
Waiting for Codex…|等待 Codex 回复…|Codex を待機中…|Codex 대기 중…|Warte auf Codex …
Ask a question or describe the revision…|提问或描述修改要求…|質問または修正指示…|질문 또는 수정 요청…|Frage oder Änderungswunsch …
Refine this proposal…|继续修改建议…|提案を調整…|제안 다듬기…|Vorschlag verfeinern …
Compiling a private copy…|正在编译临时副本…|コピーをコンパイル中…|복사본 컴파일 중…|Kopie wird kompiliert …
Only accepted edits enter your editor.|仅将已接受的修改写入编辑器。|承認した変更のみ反映されます。|수락한 변경만 반영됩니다.|Nur angenommene Änderungen werden übernommen.
Send   ⌘↩|发送   ⌘↩|送信   ⌘↩|보내기   ⌘↩|Senden   ⌘↩
Numbers|数字|数値|숫자|Zahlen
Preview PDF|预览 PDF|PDF 表示|PDF 보기|PDF-Vorschau
Accept all|全部接受|すべて承認|모두 수락|Alle annehmen
Reject all|全部拒绝|すべて却下|모두 거절|Alle ablehnen
Reject|拒绝|却下|거절|Ablehnen
Accept|接受|承認|수락|Annehmen
Discard the pending suggestions?|放弃未处理的建议？|未処理の提案を破棄しますか？|남은 제안을 버릴까요?|Offene Vorschläge verwerfen?
Accepted changes stay in the editor.|已接受的修改会保留。|承認済みの変更は保持されます。|수락한 변경은 유지됩니다.|Angenommene Änderungen bleiben erhalten.
Keep reviewing|继续审阅|レビューを続ける|검토 계속|Weiter prüfen
Discard|放弃|破棄|버리기|Verwerfen
Open a TeX source first.|请先打开 TeX 源文件。|TeX ソースを開いてください。|TeX 소스를 먼저 여세요.|Zuerst TeX-Datei öffnen.
Send whole paper|发送全文|全文送信|전체 논문 전송|Alles senden
Stopped. No new changes applied.|已停止，未应用新修改。|停止しました。変更なし。|중지됨. 변경 없음.|Gestoppt. Keine Änderungen.
Finish compiling and resolve open dialogs first.|请先完成编译并处理对话框。|コンパイルとダイアログを完了してください。|컴파일과 대화 상자 처리를 마치세요.|Build abschließen und Dialoge schließen.
Applied in the editor. Save All (⌥⌘S) writes changes to disk.|已应用，请按 ⌥⌘S 全部保存。|適用済み。⌥⌘S ですべて保存。|반영됨. ⌥⌘S로 모두 저장하세요.|Übernommen. Mit ⌥⌘S alles sichern.
Rejected. The source is unchanged.|已拒绝，源码未变。|却下。変更なし。|거절됨. 변경 없음.|Abgelehnt. Quelle unverändert.
Select a main TeX file to preview.|请选择主 TeX 文件。|メインファイルを選択。|기본 파일을 선택하세요.|Hauptdatei auswählen.
Candidate PDF · Pending edits|候选 PDF · 待审阅|候補 PDF · 未承認|후보 PDF · 검토 대기|PDF-Entwurf · Offen
Start History|开启历史记录|履歴を開始|기록 시작|Verlauf starten
The first saved version becomes your review baseline. LumenTex keeps project sources, figures, data and PDFs in Application Support on this Mac. Save any unsaved edits first. Use a dedicated paper folder.|首个已保存版本将作为审阅基线。源码、图片、数据和 PDF 将保存在本机的 Application Support。请先保存编辑，并使用独立论文文件夹。|最初の保存版を基準に、原稿・図・データ・PDF をこの Mac に保存します。専用フォルダを使い、先に編集を保存してください。|첫 저장을 기준으로 소스, 그림, 데이터, PDF를 이 Mac에 보관합니다. 전용 폴더를 사용하고 먼저 저장하세요.|Die erste Version dient als Basis. Quellen, Bilder, Daten und PDFs bleiben auf diesem Mac. Vorher sichern und einen eigenen Ordner verwenden.
Milestone…|里程碑…|節目…|마일스톤…|Meilenstein …
Refresh from disk|从磁盘刷新|再読込|디스크 새로 고침|Neu einlesen
Local history|本地历史|ローカル履歴|로컬 기록|Lokaler Verlauf
Reading the saved project…|正在读取已保存的项目…|読込中…|프로젝트 읽는 중…|Lese Projekt …
Refresh to retry.|刷新重试。|更新して再試行。|새로 고침 후 재시도.|Aktualisieren.
Project updated. Refresh to see the latest saved files.|项目有更改，刷新以查看。|更新して最新の内容を表示。|새로 고침하여 변경 사항 확인.|Projekt geändert. Bitte aktualisieren.
Submit a feature request|提交功能申请|機能をリクエスト|기능 요청 제출|Funktion vorschlagen
Feature requests|功能申请|機能リクエスト|기능 요청|Funktionswünsche
Pending|未完成|未対応|미완료|Offen
Completed requests|历史提交|対応済み|완료 내역|Umgesetzt
What would you like LumenTex to do?|你希望 LumenTex 增加什么功能？|どんな機能が必要ですか？|어떤 기능을 원하시나요?|Welche Funktion wünschen Sie sich?
One request per message. Do not include personal information.|每次提交一条，请勿填写个人信息或论文内容。|一度に一件ずつ、個人情報は含めないでください。|한 번에 하나씩 요청하세요. 개인정보는 입력하지 마세요.|Ein Wunsch pro Nachricht. Bitte keine persönlichen Daten eingeben.
Submit publicly?|确认公开提交？|公開しますか？|공개하시겠습니까?|Öffentlich einreichen?
Everyone can read this message. You cannot edit or withdraw it.|所有用户都能看到这条留言，提交后不可编辑或撤回。|全員に公開されます。送信後は編集も取り消しもできません。|모든 사용자에게 공개됩니다. 제출 후 수정하거나 취소할 수 없습니다.|Alle können diese Nachricht lesen. Ändern oder Zurückziehen ist danach nicht möglich.
Submit|提交|送信|제출|Absenden
No pending requests|暂无待处理的反馈|未対応のリクエストはありません|미완료 요청이 없습니다|Keine offenen Wünsche
No completed requests yet|暂无历史提交|対応済みのリクエストはありません|완료된 요청이 없습니다|Noch keine umgesetzten Wünsche
Older requests|更早的反馈|以前のリクエスト|이전 요청|Ältere Einträge
Newer requests|较新的反馈|新しいリクエスト|최근 요청|Neuere Einträge
Submitted · #%@|已提交 · #%@|送信済み · #%@|제출 완료 · #%@|Gesendet · #%@
Could not load requests. Refresh to retry.|加载失败，请刷新重试。|読み込めません。更新してください。|불러오지 못했습니다. 새로 고침하세요.|Laden fehlgeschlagen. Bitte aktualisieren.
Submission unconfirmed. Retry with the same message.|未收到提交确认，可用原留言重试。|送信を確認できません。同じ内容で再試行してください。|제출이 확인되지 않았습니다. 같은 메시지로 다시 시도하세요.|Keine Bestätigung. Dieselbe Nachricht erneut senden.
Too many requests. Try later.|提交过于频繁，请稍后再试。|しばらくしてから再試行してください。|잠시 후 다시 시도하세요.|Zu viele Anfragen. Bitte später versuchen.
Enter one line of up to 300 characters.|请输入单行留言，最多 300 个字符。|300文字以内の1行を入力してください。|300자 이내로 한 줄만 입력하세요.|Eine Zeile mit maximal 300 Zeichen eingeben.
Refresh|刷新|更新|새로 고침|Aktualisieren
Changes since review|上次审阅后的修改|レビュー後の変更|검토 이후 변경|Änderungen seit Prüfung
Numbers only|仅数字|数値のみ|숫자만|Nur Zahlen
No changed numbers|数字无变化|数値変更なし|숫자 변경 없음|Keine Zahlenänderungen
All saved changes reviewed|已审阅全部修改|レビュー完了|검토 완료|Alles geprüft
Non-UTF-8 file|非 UTF-8 文件|非 UTF-8 ファイル|UTF-8 아님|Kein UTF-8
Historical|历史版本|以前|이전|Früher
Reviewed|已审阅|確認済み|검토됨|Geprüft
Preview limited to 30,000 characters.|仅预览前 30,000 字符。|先頭 30,000 文字のみ表示。|30,000자까지 표시.|Vorschau bis 30.000 Zeichen.
Render first equation on each side|渲染两侧首个公式|両側の最初の数式を描画|양쪽 첫 수식 렌더링|Je erste Formel anzeigen
Use PDF comparison for partial equations or custom macros.|公式不全或有自定义宏时，请使用 PDF 对比。|一部の数式やマクロは PDF 比較を使用。|부분 수식이나 매크로는 PDF 비교를 사용하세요.|Bei Makros oder Teilformeln PDF-Vergleich verwenden.
Locate|定位|移動|위치|Zeigen
Restore this change…|恢复这项修改…|変更を復元…|이 변경 복원…|Änderung wiederherstellen …
Move to Trash…|移到废纸篓…|ゴミ箱へ…|휴지통으로…|In den Papierkorb …
Reject…|拒绝…|却下…|거절…|Ablehnen …
No saved versions|没有已保存版本|保存版なし|저장 버전 없음|Keine Versionen
Compare with disk…|与磁盘版本对比…|ディスクと比較…|디스크와 비교…|Mit Datei vergleichen …
Restore file…|恢复文件…|ファイルを復元…|파일 복원…|Datei wiederherstellen …
Restore inputs…|恢复源文件…|入力を復元…|입력 복원…|Quellen wiederherstellen …
Select a saved file.|选择已保存文件。|ファイルを選択。|저장 파일 선택.|Datei auswählen.
Two PDF versions needed|需要两个 PDF 版本|PDF が 2 版必要です|PDF 버전 두 개 필요|Zwei PDF-Versionen nötig
Build the same manuscript after a visible edit to compare pages.|修改稿件并重新编译，即可对比页面。|編集後に再コンパイルして比較します。|수정 후 다시 컴파일해 비교하세요.|Nach einer Änderung erneut kompilieren.
Earlier|较早版本|以前|이전|Früher
Later version|较新版本|以降|이후|Später
Comparing pages…|正在对比页面…|比較中…|페이지 비교 중…|Vergleiche Seiten …
No visible changes detected|未检测到可见变化|変化なし|보이는 변경 없음|Keine sichtbaren Änderungen
Next change|下一处变化|次の変更|다음 변경|Nächste Änderung
Page absent|缺页|ページなし|페이지 없음|Seite fehlt
Cited|已引用|引用済み|인용됨|Zitiert
Duplicates|重复|重複|중복|Duplikate
Show|显示|表示|보기|Anzeigen
Unused|未引用|未使用|미사용|Ungenutzt
Missing|缺失|未定義|누락|Fehlend
Incomplete|不完整|不完全|불완전|Unvollständig
Import DOI…|导入 DOI…|DOI 取込…|DOI 가져오기…|DOI importieren …
No matching references|无匹配文献|一致なし|일치하는 문헌 없음|Keine Literatur gefunden
Copy citation|复制引用|引用をコピー|인용 복사|Zitat kopieren
Rename key…|重命名引用键…|キーを変更…|키 변경…|Schlüssel ändern …
Definitions|定义|定義|정의|Definitionen
Import a reference|导入参考文献|文献の取込|문헌 가져오기|Literatur importieren
Lookup sends only the DOI to Crossref. You can also paste a BibTeX entry below.|仅向 Crossref 发送 DOI，也可直接粘贴 BibTeX 条目。|DOI のみ Crossref に送信します。BibTeX の貼り付けも可能です。|DOI만 Crossref로 전송합니다. BibTeX도 붙여넣을 수 있습니다.|Nur die DOI geht an Crossref. Alternativ BibTeX einfügen.
Looking up…|查询中…|検索中…|조회 중…|Suche …
Look up DOI|查询 DOI|DOI 検索|DOI 조회|DOI suchen
Add a .bib file to this project first.|请先添加 .bib 文件。|.bib を追加してください。|.bib 파일을 추가하세요.|Zuerst .bib hinzufügen.
Append to|追加到|追加先|추가 위치|Anfügen an
Add reference|添加文献|文献を追加|문헌 추가|Eintrag hinzufügen
Enter a valid DOI.|请输入有效 DOI。|有効な DOI を入力。|유효한 DOI 입력.|Gültige DOI eingeben.
Checks|检查|検査|검사|Prüfung
Filter findings|筛选结果|絞り込み|결과 필터|Ergebnisse filtern
No recognized metrics or sample counts|未识别到指标或样本量|指標・標本数なし|지표 또는 표본 수 없음|Keine Messwerte oder Stichproben
No matching issues|没有匹配的问题|問題なし|문제 없음|Keine passenden Probleme
Page resources|页面资源|ページ資源|페이지 리소스|Seitenressourcen
From the saved PDF. Pixel dimensions describe image resources, not their printed size.|来自已保存 PDF。像素尺寸指图片资源本身。|保存済み PDF の画像のピクセル寸法です。|저장한 PDF 이미지의 픽셀 크기입니다.|Pixelmaße der Bilder im gespeicherten PDF.
Check that these values refer to the same experiment, metric and split before comparing them.|对比前请确认实验、指标和数据划分一致。|実験・指標・分割を確認してください。|실험, 지표, 분할이 같은지 확인하세요.|Experiment, Metrik und Aufteilung prüfen.
From the last build log. Recompile to check the current layout.|来自上次编译日志，请重新编译以检查当前排版。|前回のログです。再コンパイルしてください。|최근 로그입니다. 다시 컴파일하세요.|Letztes Protokoll. Für aktuelles Layout neu kompilieren.
Project-wide scan of saved sources. Check macros and inactive files before editing.|扫描已保存的项目源码。修改前请核对宏和未使用文件。|保存したソースの結果です。マクロと未使用ファイルを確認。|저장된 소스입니다. 매크로와 미사용 파일을 확인하세요.|Gesicherte Quellen. Makros und inaktive Dateien prüfen.
Compile the manuscript first|请先编译稿件|先にコンパイル|먼저 컴파일하세요|Zuerst kompilieren
Inspecting PDF resources…|正在检查 PDF 资源…|PDF を検査中…|PDF 검사 중…|Prüfe PDF …
No matching pages|无匹配页面|該当ページなし|일치하는 페이지 없음|Keine passenden Seiten
This file matches the historical version|文件与历史版本一致|履歴と一致|이전 버전과 동일|Identisch mit früherer Version
Name this milestone|命名里程碑|節目に名前を付ける|마일스톤 이름|Meilenstein benennen
Save Milestone|保存里程碑|節目を保存|마일스톤 저장|Meilenstein sichern
Finish the build, resolve conflicts and save all edits before continuing.|请先完成编译、解决冲突并保存所有修改。|ビルドを終え、競合を解決して保存してください。|빌드 완료 후 충돌을 해결하고 저장하세요.|Build abschließen, Konflikte lösen und sichern.
Accept all saved changes?|接受所有已保存的修改？|すべての変更を承認しますか？|모든 변경을 수락할까요?|Alle Änderungen annehmen?
The saved project becomes the new review baseline.|已保存项目将作为新审阅基线。|保存版を新しい基準にします。|저장한 프로젝트가 새 기준이 됩니다.|Gesichertes Projekt wird neue Basis.
Move this added file to Trash?|将新增文件移到废纸篓？|追加ファイルをゴミ箱へ？|추가 파일을 휴지통으로 옮길까요?|Neue Datei in den Papierkorb?
Restore these lines from history?|从历史记录恢复这些行？|履歴から復元しますか？|이 줄을 복원할까요?|Zeilen wiederherstellen?
Reject this change?|拒绝此修改？|却下しますか？|변경을 거절할까요?|Änderung ablehnen?
These files already match.|文件内容一致。|ファイルは同じです。|파일이 동일합니다.|Dateien sind identisch.
Rename citation key|重命名引用键|引用キーを変更|인용 키 변경|Zitierschlüssel ändern
Save your edits before starting history.|开启历史前请先保存。|先に保存してください。|먼저 저장하세요.|Zuerst sichern.
Save all edits before creating a milestone.|创建里程碑前请先全部保存。|先にすべて保存してください。|모두 저장하세요.|Zuerst alles sichern.
Save all edits and select a bibliography first.|请先保存并选择文献库。|保存して文献を選択。|저장 후 문헌 선택.|Sichern und Bibliografie wählen.
Enter one complete BibTeX entry with a unique key.|请输入一条完整且键名唯一的 BibTeX 条目。|一意のキーで BibTeX を入力。|고유 키로 BibTeX를 입력하세요.|Vollständigen BibTeX-Eintrag mit eindeutigem Schlüssel eingeben.
Only UTF-8 bibliographies can be edited.|仅支持编辑 UTF-8 文献库。|UTF-8 のみ編集可能です。|UTF-8만 편집 가능합니다.|Nur UTF-8 editierbar.
Save changes to “%@”?|保存对“%@”的更改吗？|「%@」を保存しますか？|“%@” 변경 사항을 저장할까요?|Änderungen an „%@“ sichern?
%@ changed outside LumenTex|%@ 已被外部修改|%@ は外部で変更されました|%@ 외부 변경 감지|%@ wurde extern geändert
Clean build files in %@?|清理 %@ 的编译文件？|%@ の生成物を消去しますか？|%@ 빌드 파일을 정리할까요?|Hilfsdateien in %@ entfernen?
This removes the local build cache and common TeX outputs with matching source names, including .log and .out files in subfolders.|将清理本地编译缓存及与源文件同名的常见输出，包括子文件夹中的 .log 和 .out 文件。|ローカルキャッシュと同名の出力（サブフォルダの .log と .out を含む）を消去します。|캐시와 하위 폴더의 .log, .out 등 소스와 이름이 같은 출력 파일을 삭제합니다.|Löscht Cache und gleichnamige Ausgaben einschließlich .log und .out in Unterordnern.
Send %@ TeX source(s) to Codex?|向 Codex 发送 %@ 个 TeX 源文件？|%@ 件のソースを Codex に送信しますか？|소스 %@개를 Codex에 보낼까요?|%@ TeX-Dateien an Codex senden?
%@ characters including edits. Only the main file and directly resolved TeX inputs are included.|共 %@ 字符，含当前编辑。仅发送主文件和可从明确路径解析的输入文件。|編集中の %@ 文字。メインと明示された入力のみ送信します。|수정 포함 %@자. 기본 파일과 명시한 입력만 포함합니다.|%@ Zeichen mit Änderungen. Nur Hauptdatei und explizite Eingaben.
Restore %@ files from “%@”?|从历史记录恢复 %@ 个文件（%@）？|%@ ファイルを「%@」から復元しますか？|%@개 파일을 “%@”에서 복원할까요?|%@ Dateien aus „%@“ wiederherstellen?
Keep newer files without a previous copy. Recompile to refresh PDF.|保留没有旧副本的新文件。请重新编译以更新 PDF。|新規ファイルは残ります。再コンパイルで PDF を更新。|신규 파일 유지. 다시 컴파일해 PDF를 갱신하세요.|Neue Dateien bleiben erhalten. PDF neu kompilieren.
Rename %@ to %@?|将 %@ 改为 %@？|%@ を %@ に変更？|%@을 %@로 변경할까요?|%@ in %@ umbenennen?
Update one definition and %@ citations.|将更新一处定义和 %@ 处引用。|定義と %@ 件の引用を更新。|정의와 인용 %@개를 갱신합니다.|Eine Definition und %@ Zitate ändern.
"""
}

public func L(_ source: String, _ arguments: CVarArg...) -> String {
    let format = InterfaceLanguage.current.text(source)
    return arguments.isEmpty ? format : String(format: format, arguments: arguments)
}
