# CLAUDE.md

この repo で作業するための指示。

## 用語

UI / 設定 / コードの用語は、すべて [`docs/glossary.md`](docs/glossary.md) に従う。正式な名前
（`FacetCore`、`FacetAdapterNative`、`WindowBackend`、`mac desktop`、`facet workspace`、
`facet view`、`isolate desktop`、`AX target`、`pal`、`loading skeleton` など）を使い、
`Don't call it:` の側にある同義語は**使わない**。

中心になる概念は厳密に分ける。階層は **mac desktop（型付き）> section > window** である。

- **mac desktop** は macOS ネイティブの Space のこと。`[desktop.N]` で `workspace` | `isolate` の
  型が付く。コードでは `MacDesktops` / `DesktopMeta` / `[[desktop.N.section]]` で、section はどれも、
  今は workspace の空間的な（SPATIAL）セルである（t-ec9s）。
- **facet workspace** は facet による window のまとまり（`WorkspaceCatalog`）。
- **facet view** は UI（`tree`/`grid`/`rail`）。
- **isolate desktop** は `[desktop.N] type=isolate` の mac desktop。match + layout によるタイルが
  常に有効で（ALWAYS-ON）、match しない window は anchor-park される。tree 専用（t-0sbm）。廃止した
  ブラウザのタブ式の **board** 層（t-wrd2/#368 → t-0sbm で削除）を置き換えたもの。

以前の **section-lens** の `lens` は、`facet lens NAME` で有効にする、workspace をまたぐ VIEW の
フィルタだった。これは t-ec9s で廃止した（その `apply` が担っていた、match した window に自動で tag を
付ける用途は `[[rule]]` に移った）。残った desktop の型は、t-mqqw で `lens` → `isolate` に改名した。
光学の比喩は、映すものに触れないと主張する。しかしこの desktop は、match した window をタイルし、残りを
anchor-park し、そこを離れても何も un-park しない。**`lens` は今や死語である** — `type = "lens"` は
黙らずに拒否し、alias には決してしない。

**orphan**（どの facet workspace にも属さない window、`WindowSlot.workspace == nil`）も、t-6rbc で
死語になった。**facet が orphan を作ることはありえなかった**。唯一の作り手
（`WorkspaceCatalog.setOrphan`）は、t-qtpx が ws→lens の DnD を消したときに、最後の呼び出し元を失って
いた。だから tree の遺失物の受け皿（`unassigned = true` の section）は、空にしかなりえなかった。facet が
持たないものを持つと主張する UI で、`lens` と同じ種類の嘘である。
**「管理下の window は、どれもちょうど 1 つの workspace に属する」は、今や型である** —
`WindowSlot.workspace: Int` であって Optional ではない。そして `unassigned = true` は廃止したキー
である（黙らずに捨てる。「設定」の節を見る）。

**これを、残っている `holding` section と混同しない**（`ProjectedSectionType.holding`、id は
`holding:1`）。こちらは isolate desktop の match しない window で、anchor-park され、
`show-non-matching = true` のときに一覧に出る。それらの window は workspace に割り当て済みである —
holding は生きていて、変わっていない。（以前は `.unassigned` として作られていた。それこそが、t-mqqw が
改名して取り除いた嘘である。）

Apple 自身の SLS / `NSWorkspace` API の名前は、そのまま使う。
用語の追加や改名は、コードの変更と同じ PR に入れる。

## これは何か

`facet` — Swift で書いた、macOS 用の workspace + window manager。複数の view
（`view --open tree|grid|rail`）と、ネイティブの AX/CGS backend（`FacetAdapterNative`。v2.0.0 からは唯一の
backend）を持つ。SIP は有効のままで、公開 API + AX だけを使う。Swift 6、macOS 26+。

## 共有ライブラリ（atelier）

facet は、swift app family の共有ライブラリに乗っている（計画:
[atelier](https://github.com/akira-toriyama/atelier)）。facet の theme は、かつて family の参照実装
だった（目標: 「facet の theme を真似る」と二度と言わないこと）。しかし Phase V がその theming を
**sill** に切り出し、facet 自身も**共有ライブラリの利用者**になった。共有ライブラリが持つ責務は、
**ライブラリの側で拡張し、再実装は決してしない**。module → target の正確な配線は、
[Package.swift](Package.swift) が正である。

- **[sill](https://github.com/akira-toriyama/sill)** — theming / 設定 / CLI の共有の土台。facet が
  使うもの:
  - `Palette`（純粋、AppKit なし）— `canonical(_:)` が、有効な `--theme=` の名前の唯一の情報源。
    `FacetCore` に AppKit を入れない規則を破らない。
  - `PaletteKit`（`@MainActor`、`ResolvedPalette`）— `pal` var の実体
    （[Sources/FacetView/Palette.swift](Sources/FacetView/Palette.swift) が re-export する）。
    preset（`ThemeSpec`）も sill の側にある。
  - `Effects` — view の視覚効果（border など）。
  - `Motion`（純粋）— 動きの計算。window の slide と rail の carousel の easing の曲線（`ThemedTransition.Easing`）と、
    slide の途中の枠（`ThemedTransition.lerp`）。時計と描画は facet の側が持つ。
  - `ConfigSchema` — 1 つの宣言的な `Spec`（`FacetConfig.configSpec`）が、config.toml のすべての block の
    decode と、`config --emit-schema`（taplo の補完）と、`config --validate` を動かす → この 3 つはずれようが
    ない。
  - `LogKit`（純粋）— 2 段の logger。facet 全体の `log` の実体（*ログ* の節を見る）。
  - `FileWatch` — config.toml の hot reload（`FileWatcher`）。[Main.swift](Sources/FacetApp/Main.swift) が、
    最初の読み込みより前に始める。
  - `ThemeKit`（AppKit の widget）— `ThemedTextField` は、tree の打ち込んで絞り込む検索欄である
    （facet-3。host の key monitor が、その生きた `isComposing` / `focus()` のハンドルを必要とする）。
  - `ThemeKitUI`（SwiftUI の widget）— SwiftUI への移行（#448 tree / #456 grid / #457 rail）からの、
    3 つの view すべての描画面。tree の下に `ThemedListView`、grid の下に `ThemedGrid`、3 つの view の
    `[border]` の枠に `AnimatedBorderView`（設定からの写しは `FacetView` の `SurfaceBorder` だけ）、tree の
    パネルの背景と blur に `ThemedBackdropView`、loading skeleton の棒に `ThemedSkeletonView` を使う。
    `FacetView`・`FacetViewTree`・`FacetViewGrid`・`FacetApp` が link する。sill を上げるときに
    最も影響の大きい module である（Package.swift の pin のコメントを見る）。
  - `ListCore`（純粋）— tree の DnD の計算（`DragContext` / `DropTarget` / drag の候補）。drop の経路の
    ために、`FacetApp` も link する。
  - `GridCore`（純粋）— grid の計算（`nextGridIndex` / fit のサイズ決め）。host が動かす、grid の
    キーボード操作の裏にある。
- **[swift-toml-edit](https://github.com/akira-toriyama/swift-toml-edit)** — family で唯一の TOML 実装
  （`Toml` module）。もとは sill の tree の中にあり、0.11.0 で独立した repo に分かれた。`import Toml` は
  変わらない。facet は設定の parse に使う。
- **自己完結ではない — 共有の候補は sill への PR を検討する**: app の側で実装する前に、
  「これは 2 つ以上の app で重複することになるか」と問う。そうなるなら、sill への PR を検討する
  （共有のしすぎもしない。負債ゼロ ≠ すべてを共有する）。

## build / 実行

```sh
swift build                # compile
swift test                 # tests
.build/debug/facet         # raw client (use ./run.sh for the .app bundle)
```

commit の前に、`swift build` と `swift test` の両方を手元で通す。どの toolchain で動くかと、`no such module 'XCTest'`
で落ちたときの直し方は、hub の [docs/swift-toolchain.md](https://github.com/akira-toriyama/.github/blob/main/docs/swift-toolchain.md) にある。

`@main enum FacetApp` は [Sources/FacetApp/Main.swift](Sources/FacetApp/Main.swift) にある
（`main.swift` のトップレベルのコードではない）。test が入った後も、実行可能 target に対する XCTest の
`@testable import` が動き続けるようにするためである。**`main.swift` ファイルを再導入しない** —
`@testable import` が壊れる。

### facet の debug（エージェントの実行ループ）

facet は常駐する GUI の agent なので、変更の検証とは、本物の app を動かして見ることである。AI エージェント
（Claude Code）が使うループ:

```sh
./run.sh          # build release → kill any running facet → launch Facet.app
./stop.sh         # kill all facet instances (release / dev / raw SwiftPM)
FACET_DEBUG=1 .build/release/facet 2>&1 | tee /tmp/facet-bug-$(date +%H%M%S).log &
                  # foreground server with verbose log (FACET_DEBUG
                  # mirrors to stderr; no --debug flag since #114, it's
                  # env-var-triggered; timestamped so runs don't pile
                  # up); read the file directly to inspect
```

- **debug の間、エージェントは `./stop.sh` / `./run.sh` / `swift build` を自由に実行してよい** — 毎回
  聞く必要は無い。人間がパネルを操作して（クリック / ドラッグ / キー）報告し、エージェントが build と
  再起動を進める。（これと対になる決まり: エージェントは、出力を貼ってもらうのではなく、
  `/tmp/facet*.log` を直接読む。）
- **ホスト PC での GUI の検証には同意が要る。Tart VM では自由にしてよい。** build、再起動、ログを読む
  ことは、いつでもしてよい。しかし、*検証のためにホストで facet の GUI を動かすこと*（パネルの起動、
  `screencapture`、`osascript` によるクリック。画面とキーの focus を奪う）は、**先に人間の OK が要る**。
  **Tart VM** の中（まっさらな環境でのテスト。参考資料 → *Sandbox / VM testing*）では、同意なしで自由に
  検証する。**ホスト**で GUI を動かすときは、さらに 2 つ守る。
  (1) 終わったら、**作業中の window（task を動かしている VSCode / Claude Code の window）を、はっきり
  見える位置に戻し**、人間が再開できるようにする。(2) 無人で自動の GUI 操作は、1 回の連続を
  **約 10 分**までにするのを目安とし、それより長く動かすよりも、人間に確認する。
- **GUI の不具合は、理屈の前に観察する。** 画面の録画からはフレームを切り出せるので
  （`ffmpeg -i in.mov -vf fps=3 f_%02d.png`）、その PNG を直接読む。`FACET_DEBUG` は、Controller /
  Adapter の hot path のイベントをすべてログに出す。フレームの中のカーソルの形とパネルの位置で、クリックが
  的に当たったかが分かる — 推測ではなく事実である。
- **2 つ以上の修正が効かなかったら、sandbox で切り分ける。** AppKit だけの `.executableTarget`
  （FacetCore / View に依存しない）で、問題の構造をいくつかの設定違いで開くと、facet の雑音なしに OS の
  振る舞いを A/B テストできる。実例は `panel-sandbox` という実行可能 target（`NSPanel` の `styleMask` の
  8 種の違いを 4×2 の grid に並べたもの）で、chevron → `.resizable` への切り替えは、これで見つけた。
  参考資料 → *Debugging methodology* を見る。

## 自明でない制約 — 編集の前に読む

### 層の規則（プロジェクトの背骨）

- **3 つの層は譲れない**: `FacetCore` は純粋なロジック（CoreGraphics は可。AppKit なし / backend なし /
  OS とのやり取りなし）。`FacetAdapter*` は backend（今は AX/CGS）を包み、その型が現れてよい*唯一の*
  場所である。`FacetView*` は GUI だけを持つ。層をまたいでいるなら、それは必ず、protocol が欠けている
  ことを意味する。
- **backend 固有の型は、その adapter の module の中にとどめる**。backend に依存しない
  [Sources/FacetCore/Models.swift](Sources/FacetCore/Models.swift) の型への変換は、境界で行う。view と
  controller に、adapter の内部の型を決して見せない。
- **view は `WindowBackend` protocol と話し、具体的な adapter とは決して直接話さない**。Phase ε の rift の
  廃止が module 1 つの差し替えで済んだのは、このおかげである。将来の adapter を、view のコードに触れずに
  入れられるのも、このおかげである。

### view 層の契約 — 壊さない

- **`pal` は `@MainActor` の、module レベルの var** — sill の PaletteKit（`ResolvedPalette`）で定義され、
  [Sources/FacetView/Palette.swift](Sources/FacetView/Palette.swift) を通して re-export される。view の
  どのファイルも、`pal.foreground`、`pal.muted`、`pal.primary` などを何十か所も参照している。`pal` var を
  `Theme.current` のような名前に改名しない。振る舞いの得はゼロなのに、view の側の約数百行に触れることに
  なる。（Tailwind 風のフィールド名 — `foreground` / `muted` / `primary` / … — は、sill の Phase V の
  `ThemeSpec` から来ている。`pal` という var の名前自体は残す。）
- **theme の preset は、facet ではなく sill にある。** `ThemeSpec` の preset（`.terminal` / `.dracula` /
  `.system` など）は、純粋な `Sendable` の値（UInt32 の hex）である。`@MainActor` の制約が*解決した*側
  （`ResolvedPalette` / `resolve(_:)`）に付くのは、Swift 6 では `NSColor` が `Sendable` でないからである —
  main actor の外で palette を `NSColor` に解決しない。
- **window の title は AX で解決する**。`AXTitles.resolve` が `kAXTitle` を直接読む。短い TTL で cache し、
  main の外でだけ動く。backend だけで `Window.title` が埋まると思わない。
  （メモリ: [[window-titles-ax-resolved]]。）
- **facet に `NSScrollView` は残っていない** — どの一覧も、sill の `ThemedListView` の中でスクロールする
  （tree は #448 / t-67th から、tag と section の editor は t-2d89 から）。そのため `FlippedClipView` と
  facet 自前の `ThemedScroller` は無くなった。AppKit の scroll view が要るように見える一覧は、sill の不足
  であって、facet にクラスを足す理由ではない。
- **tag editor と section editor は、SwiftUI の見た目をかぶせた状態機械である**（t-2d89）。操作が何をするか
  は、純粋な `TagEditState` / `SectionEditState` にある（`FacetView` の中。それぞれの test が固定する）。
  `TagEditPanel` / `SectionRenamePanel` は、それを `EditPopover` の殻の中に sill の部品で描画し、返された
  effect を実行する。field の書き換えは、その field の `ThemedTextFieldHandle` を通す。これは IME の変換中は
  拒否する — 行のクリックも同じである。2 つの editor は 1 つの枠を共有する（`EditorSlot`。
  `Controller.presentEditor` を通してだけ開く）。どちらかを開くともう片方が閉じ、最初の editor が設定した
  activation は引き継がれる（t-67hz ⑩）。
- **drag の状態の寿命は、backend との往復を表すフラグである**。マウスのイベントのフラグではない。`mouseUp`
  で消さない — backend が移動を確認したときに消す。メモリ: [[grid-drag-state-lifecycle]]。

### M2 / M5 の境界

- **ネイティブの adapter が唯一の backend である**（v2.0.0 で rift を廃止した）。M5 は完了している。次の
  すべてを出荷した。詳しい契約は、`facet --help` と [docs/architecture.md](docs/architecture.md) を見る。
  - Phase α（workspace + focus + AX イベント）
  - β（anchor hide、closeWindow）
  - γ（BSP + stack のタイル、AX の role による sheet / dialog / palette の自動 float。タイルの CLI は
    `facet workspace --layout NAME` / `--retile` と、`facet window --toggle-float` /
    `--toggle-orientation` / `--cycle-stack next|prev`。Theme C #81/#82 で主語 + 動詞の形に作り直した）
  - δ（ディスプレイの再構成）
  - ε（rift の廃止）
- **AX の helper は `FacetAccessibility` にある**（M5 で切り出した。Phase ε が rift を廃止した後の今、
  利用者は `FacetAdapterNative` だけ）。`AXFocus`、`AXTitles`、`Focus.assert` / `withRetry`、`AXGeom`
  （window の検索 / 位置 / サイズ / close ボタン）、`Displays`（点を含む画面）、`WindowEventObserver`
  （app ごとの AX の購読）が、すべてここにある。新しい AX のコードは、本当に backend 固有でない限り、
  ここに入れる。
- **mac desktop ごとの workspace**（メモリ [[facet-per-native-space-ws]]）: mac desktop（ネイティブの
  macOS の Space）は、それぞれ独立した `WorkspaceCatalog` を持つ。`NativeAdapter` は、有効な catalog を
  mac desktop の id で退避し、`refreshCatalog` の中で移動先の mac desktop のものに入れ替える。
  - 有効な mac desktop の id と Mission Control の順番は、**読み取り専用**の private SkyLight で読む
    （`FacetAccessibility` の `MacDesktops`。`SLSGetActiveSpace` / `SLSCopyManagedDisplaySpaces` を dlsym で
    結び付ける）。Apple の SLS のシンボル名はそのまま使う。**読み取りだけ、が規則である** — facet は、
    mac desktop をまたいで window を動かすことは決してしない（それには SIP を切る必要がある。
    [[facet-hide-fork-scope]] の method 4 を見る）。SkyLight が使えない → `activeMacDesktopID == 0` →
    共有の catalog 1 つ（この機能が入る前の振る舞い）。
  - `[[desktop.N.section]]` の設定は、順番をキーにする。catalog の状態はセッション限り（決して永続化しない）
    で、再起動時に、生きている window から組み直す。
  - **mac desktop には型を付けられる** — `[desktop.N]` は、`type = "workspace" | "isolate"` を持つ
    1 つだけの table である（t-0sbm。順番 1 つ = desktop 1 つ = 型 1 つ。section だけの設定は `workspace` を
    意味する）。**isolate desktop** は、`match`（必須）+ `layout` / `show-non-matching` / `label` を table に
    直接持つ。その mac desktop が有効な間、facet は常に、match した window を isolate の `layout` でタイルし、
    残りを anchor-park する（`applyIsolatePark`。平らで、`effectiveWorkspaceList` はちょうど 1 つの workspace を
    用意する）。isolate desktop は tree 専用で、そこでの `view --open grid` / `view --open rail` は黙らずに拒否する。
    用語集の `### isolate desktop` と、[docs/architecture.md](docs/architecture.md) の
    "The typed-desktop layer" を見る。（以前の board 層 — `[[desktop.N.tab]]`、`facet board`、切り替えの
    帯 — は、t-0sbm で廃止した。）
  - **opt-in の規則**: `[[desktop.N.section]]` か `[desktop.N]` の block が 1 つでもあれば、facet は設定した
    mac desktop だけを管理する。ほかには触らない（adopt も park もしない。`workspaces()` は空 → Controller の
    空リストの guard がパネルを隠す）。`[[desktop.N.section]]` / `[desktop.N]` がまったく無い → すべての
    mac desktop を全体の既定で管理する（`FacetConfig.isMacDesktopManaged` は、どちらの形でも判定する）。
  - **opt-in を宣言するのは文面であって、decode を生き残ったものではない**（t-r5yz）。desktop の block が
    すべて decode に失敗した設定では、facet は**何も**管理しない — すべての desktop の管理へと「回復」は
    しない。decode 後の設定からは、2 つの場合は同じに見える（どちらも desktop は 0）。そこで
    `FacetConfig.declaresDesktopBlocks` が、生の見出しを読んで見分ける。desktop を名指す block に typo が
    あったせいで、ユーザーが設定していない desktop まで奪うこと。それが、typo が layout を壊しうる唯一の道で
    ある — 再び開かない。
  - **workspace の section には、任意の `label` で、設定から名前を付けられる**（§A / t-0018 が、以前の
    「設定からは決して名付けない」規則を覆した。以前の `[desktop.N]` の、名前による seed は廃止のまま）。
    `[[desktop.N.section]]` は、今はどれも workspace の空間的な（SPATIAL）セルである（t-ec9s が section の
    `type` / `match` / `apply` を外した）。空でない `label` は workspace に名前を付ける。`label` が空か無ければ、
    workspace は名前なしのままで、1 始まりの index で表示する（§B が、emoji の自動命名の pool
    `WorkspaceNaming` を廃止した。section の見出しはすべて `sectionDisplayLabel(index:label:)` で組み立てる →
    `index` か `index (label)`、§D）。
  - `label` は任意である。1 つの mac desktop の中で、空でない `label` は一意でなければならない（黙らずに警告し、
    最初のものを採る。空の label は重なってよい — 名前の解決は label のある workspace だけを対象にし、
    名前なしのものは index で指す）。実行時の `facet workspace --rename` は、今までどおり上書きする。
    （同一性のキーは、label ではなく、変わらない section id である — [[facet-pivot-section-lens-model]] を
    見る。）
- **loading skeleton は CLI で起動し、自動では出ない**（`facet view --open tree --loading MS`）: macOS には
  mac desktop の切り替え前の hook が無い。だから facet は、ちらつきを隠せるほど早く切り替えを検知できない。
  代わりに、外部のツール（chord）が、切り替えのキーの*前に* `--loading` を送る。`Controller.showLoading` が
  tree のパネルの skeleton（`LoadingSkeleton`。`PanelHost` が描く）を出す。それは、tree の中身（行、選択、
  mac desktop）が、出したときの下の中身と次に*違った*とき（自動の消去）か、`MS` が過ぎたとき（上限）まで
  保たれる。backend のイベントや activeSpaceDidChange による自動起動を再導入しない — 必ず遅すぎる
  （mac desktop が確定するのは、キーを押してから約 0.7 秒後）。メモリ: [[facet-per-native-space-ws]]。
- **ユーザーが隠した window は、タイルの枠を手放す**（Cmd+H / Cmd+M）。`WorkspaceCatalog.reconcileHidden` は、
  管理下で `isOnscreen=false` の window を layout から切り離し、隣の window が枠を取り戻せるようにする。
  window は `windowMap` に残し（WS の割り当てと mark は生き残る）、画面に戻ったら末尾に付け直す。facet 自身の
  park は、画面上の anchor の細い帯を使う（`isOnscreen` は true のまま）。だから、これを引き起こすのは、
  本当にユーザーが隠したときだけで、facet 自身は決して引き起こさない。tree はその window を、薄く、`hidden` の
  badge 付きで表示する。クリックすると元に戻る（`WindowBackend.revealWindow`: app の unhide +
  最小化の解除 + focus）。検知は AX のイベントで行い（≈0.3 秒）、2 秒の poll を安全網にする。その手前に、
  Space の切り替えで一時的に画面外になるものを無視する、2 tick の gate がある。メモリ:
  [[facet-window-policy]]。
- **bundle id は `com.facet.app` である**（M2 は完了。[Info.plist](Info.plist) で設定）。
  この id は、TCC の許可と自己署名の証明書の同一性のキーなので、変えない。
- **`package.sh` と `setup-signing-cert.sh` は、fleet-sync が配る正本の写しである**。直すときは、
  `akira-toriyama/.github` の `fleet/` にある同じ名前の file を変える。どうしてその形なのかは、script のコメントに
  ある。facet の値は [app.vars](app.vars) に書く: bundle の名前は `APP`、icon は `ICON`、identity の名前は
  `SIGNING_CN`。

### CLI の表面

- **コマンドは 1 つの表 `FacetApp.grammar` にある**（`FacetApp+Grammar.swift`、sill の CLIKit）。argv の解釈、
  ``--help``、使い方の誤り、exit code の一覧は、すべてそこから出る。server に送る verb は、
  `controlCommand(for:)` にも wire の文字列を足す。wire の文字列は凍結している（古い CLI が新しい server を
  動かせるようにする）。変えるときは、`CLIDispatchTests` の表が落ちる。
- **view ごとの対称な操作**: ``view --open NAME``、``view --hide NAME``、``view --toggle NAME``。新しい view（dock、
  palette、hover-bar など）を足すのに要るのは、``FacetApp.canonicalViews`` の 1 項目と、
  ``Controller.dispatchView/Hide/Toggle`` の対応する case だけである。この型を保つ — view ごとの独自の
  フラグを再導入しない。
- **``facet section`` は、任意の section（workspace のセルか、isolate desktop が合成する ``matched`` /
  ``holding`` の section）を、tree の並び順の 1 始まりの index か label で指す** — 統一した指定の層である。
  ``--focus N|LABEL`` は workspace を切り替える。合成した section の裏には workspace が無いので、統一した
  ``focusFirstWindow(inSectionID:)`` を通して、その最初の window に focus する。section-lens の ACTIVATE の
  概念は t-ec9s で廃止したからである。解決は、``lastSections`` を読む ``addressableSections()`` で行う。
  第 3 の種類は無い: 遺失物の受け皿の ``unassigned`` は、orphan の概念とともに無くなった（t-6rbc）。
  ``--rename N "label"`` は、表示の label を実行時に設定する（§E）:
  - **workspace** → catalog の ``renameWorkspace``。
  - **isolate desktop の ``matched`` section** → DESKTOP の名前、つまり ``[desktop.N] label`` を変える
    （t-j7ps）。セッション限りの ``Controller.isolateLabelOverride`` で、projection の境界で純粋な
    ``applyIsolateLabelOverride`` が適用し、``--match`` と同じ条件で **snapshot を通して永続化する**
    （``ConfigSnapshot.Overrides.isolateLabel``）。backend は呼ばない — label は window を動かさない。
  - **isolate desktop の ``holding`` section** → **黙らずに拒否する**: match からの引き算で合成されるもので、
    label は固定の ``""`` であり、名前を書き込む設定キーも無い。（この拒否は、section の種類が分かる
    ``renameSection`` に置く。payload の文字列しか見ない ``IsolateDesktopGate`` には置かない。
    gate に戻す「整理」をしない。）
  - 空 → 元に戻す。

  ⚠️ **isolate の label の上書きは、順番をキーにし、projection の出力に適用する — 入力には決して適用しない。**
  matched section の id は ``section:0:<label>`` で、設定の label が焼き込まれている。だから id をキーにした
  改名は、自分のキーを動かしてしまい、次の reconcile で消える。このずれは、すでに一度起きた
  （``isolateMatchOverride`` が順番をキーにするのは、そのためである）。同じ理由で、設定の ``label`` が
  変わったら、``reloadConfig`` は古い label の上書きを捨てなければならない。そうしないと、snapshot が
  忘れられた上書きを焼き直し、auto-promote が手での編集を黙って元に戻す。

  ``--match N "expr"`` は、isolate desktop の match の対象を変える（セッション限りで、順番をキーにする
  ``isolateMatchOverride``、D6。adapter の ``setIsolateMatch`` に渡すので、表示と park は足並みがそろう）。
  同一性は、変わらない section id に置いたままである。
  GUI の対は、tree の見出しの右クリックの ``Section ▸ Rename``（``beginSectionRename`` →
  ``SectionRenamePanel``）と ``Edit match``（``beginSectionMatchEdit``、isolate desktop）である。同じ
  ``renameSection`` に行き着くので、CLI と GUI が食い違うことはありえない。（t-j7ps より前は、CLI を拒否した
  gate を GUI がすり抜けていた。これは CLI-first への違反である。そのうえ、その改名は、書く先を持たない
  snapshot の writer に捨てられていた。）
  送信の形式 ``section-rename:<index>:<label>`` は 1 回だけ分割するので、label は ``:`` を含んでよい。
- **2 つの世界の gate — isolate desktop が拒否するもの**（``FacetCore`` の ``IsolateDesktopGate`` が唯一の
  置き場所。``Controller`` は、DNC の ``switch`` の前に 1 回と、``dispatchView`` / ``dispatchToggle`` で
  もう 1 回、これを参照する）:
  - **tree 専用** — `view --open grid` / `view --open rail`（とその toggle）は、黙らずに ``setError`` を出し、何もしない。
    isolate desktop の構成員は動的なので、サムネイルにする固定の絵が無い。tree は、合成した 1〜2 個の
    section を描く（``FilterProjection.projectIsolateDesktop`` — matched と、任意の、match しない holding。
    t-ec9s が、これを設定の ``DesktopSection`` から切り離した）。
  - **workspace の集合を変える動詞と、有効な workspace への動詞も拒否する** — ``workspace --add`` /
    ``--remove`` / ``--rename`` / ``--move`` / ``--focus`` と、``workspace --layout``。isolate desktop は
    平ら（``effectiveWorkspaceList`` はちょうど 1 つの workspace を用意する）なので、これらには働きかける
    相手が無い。しかも ``--add`` は、anchor-park の範囲が頼る N=1 の不変条件を実際に壊す。
    （``section --rename`` は、t-j7ps まではこの一覧にあった。今は ``[desktop.N] label`` を改名する。
    gate は payload の文字列の分類器で、section の種類ごとの拒否を中に置くことはできない。）
  - **タイルの微調整は、意図して gate にかけない** — ``--retile`` / ``--balance`` / ``--rotate`` /
    ``--mirror`` は、同じ layout mode の中でタイルした集合を整えるものである。だから、workspace の desktop と
    まったく同じに、効いて残る。window の動詞、scratchpad の動詞、tag、``section --focus``、
    ``section --match`` も、そこで動く。これらを gate に入れる「整理」をしない。

  （``facet board`` は、board 層とともに t-0sbm で削除した。）
- **tree は、キーボード操作の（active）mode で直接開く** — **``--active`` の修飾は無い**（``view --open tree``
  自体に畳み込んだ。フラグ、``view:tree+active`` の DNC の mod、``activeFlag`` の parse とその 2 つの検証は、
  すべて削除した）。
  - ``view --open tree`` と、toggle で出すこと（``view --toggle tree``）は ``enterActive`` を呼ぶ。activation policy を
    ``.regular`` に変えて key を取る。だから、↑↓ / Enter / 検索（``s``）/ tag の管理（``t``）が、パネルが
    出た瞬間に動く（Spotlight 風。hotkey でそのまま入れる）。
  - **#66 は、focus する前に key を返すことで守る**: 行への操作（SwiftUI の行のクリック →
    ``PanelHost.onActivateRow``、または Enter → ``activateTreeCursor``。どちらも、唯一の振り分けの helper
    ``Controller.activateTreeRow`` に行き着く）は、最初に ``exitActive(restore: false)`` を呼ぶ。そのため
    facet は key を手放し、同じ app の window に公開の AX で focus できる（パネルの ``canBecomeKey`` は、
    sill の ``ShellPanel.keyMode`` が制御する。``PanelHost.makeKey`` までは ``.never``。クリックの後に、
    focus *しながら* パネルが key を持ち続けることは決してない）。
  - 操作の後、パネルは必ず、休止の状態である passive に落ち着く。``Desktop N`` の見出しの右クリック
    （Search → ``enterSearchFromMenu``）は、今までどおり自分で active になる。
  - **facet は agent だけで起動する** — 起動時にパネルは出ない（設定キー ``default-view`` は削除した）。
    tree が出るのは、明示的に呼び出したとき（``view --open tree`` / chord の hotkey）だけで、それは必ず
    ``enterActive`` する。だから facet は、起動時に focus を奪うことが決して無く、*しかも*、出ている tree が
    キーボードに反応しないことも決して無い。grid は、作りとして常に key/active である。rail は常に passive で
    ある。メモリ: [[facet-same-app-window-focus-skylight]]。
- **``--edge top|bottom|left|right`` も修飾である**（M9-3）。``view --open rail`` と一緒のときだけ意味を持つ
  （DNC では ``view:rail+edge:NAME`` になる）。``view --open rail`` の無い ``--edge`` は、黙らずに ``exit 2`` に
  なる。rail の strip を画面のどの辺に付けるかを選ぶ（`mac desktop` には依存しない）。strip の軸が、どの矢印で
  たどるかを決める（top/bottom → ←/→、left/right → ↑/↓）。設定の初期値は ``[rail] edge``（黙って bottom に
  clamp する）。strip の見出しは、どの辺でも水平の帯のままである（文字は回転させない。label/サムネイルの
  セルを縦に積む）。
- **strip/hero の分け方は `[rail] strip`（画面の短い辺に対する %）である**。サムネイルの倍率の上限で、残りを
  hero が埋める。短い辺を基準にする（交差軸ではない）ので、どの向きでも、どの大きさのディスプレイでも、
  釣り合いが保たれる。交差軸の割合では、縦長のとき（交差軸 = 長い辺）に strip が太くなりすぎた。
  - サムネイルは**両端揃え**にする: 表示するセルが、``railCellGap`` を 1 つずつ挟んで並びを埋めるように
    大きくなる（均等で詰まった隙間、≈ 全幅）。上限は ``strip`` である。セルが少なすぎて上限を超える
    ときだけ、まとまりは大きくなるのをやめ、両端に余白を取って中央に寄る。その後、帯は実際のサムネイルに
    **自動で合わせる**（だから ≤ ``strip``%）。
  - ``[rail] cells`` は、表示するセルの数の**上限**である（``visible = min(cells, n)``）。残りは回転して
    出てくる。奇数にはそろえない — 偶奇に関わらず、有効なものを offset 0 で中央に固定する。
  - 純粋な helper の `railScaledPads`（短い辺で拡縮する隙間）は FacetCore にある。メモリ:
    [[facet-rail-decisions]]。
- **rail は、有効なものを中央に置く CAROUSEL である**（2-b）: 有効な workspace を strip の中央に固定し、残りを
  円状に広げる。たどる矢印は strip を回転させる（中央 = 選択。Return / クリックで、中央のものに切り替えて
  閉じる）。``[rail] cells`` より多い workspace は、両端を少し見せながら回転して出てくる — **スクロールは
  無い**。幾何の計算は純粋である（FacetCore の `railBands` / `railCarouselOffsets`、unit test 済み）。これは
  M9-4 の、収めるかスクロールするかの model を置き換えた。`scrollOffset` / `railScrollToShow` を再導入しない。
  設計: メモリ `[[facet-rail-decisions]]`。
- **フラグだけの、tree の alias は無い**。``--show`` / ``--hide`` / ``--toggle`` の単独の形は外した — view の
  操作は、どれも NAME を明示する（``--active`` は完全に削除した。上の「tree は、キーボード操作の（active）mode で
  直接開く」を見る）。正式な形を曖昧にしないためである（「``view --hide`` は ``view --hide tree`` の略か、それとも昔の
  単独の動詞か」という余地を残さない）。短縮形はユーザーの shell の alias の問題で、facet の問題ではない。
  フラグだけの形を再導入すると、新しい view（dock、palette など）が入ったときに、view ごとの振り分けの曖昧さも
  再導入することになる。
- **``view --open NAME`` は冪等（表示する）で**、toggle ではない。toggle には ``view --toggle NAME`` を使う。表示の操作を
  toggle に後退させない。
- **typo は黙らずに拒否する**: 知らない view / theme の名前は、stderr のメッセージ付きで ``exit 2`` になる。
  黙った fallback は、意図して用意していない — typo は目に見える形で失敗するべきである。
- **状態を変えるスクリプトは ``--dry-run`` に従い、既定でログを tee する**。ユーザーの環境を変えるスクリプト
  （画面の録画、マウスのイベント、ネットワークへの投稿、repo の外へのファイルの書き込み）は、次を備える:
  - ``--dry-run`` — 実行する代わりに、何が起きるかを表示する（clig.dev の *robustness*: 状態の変更を先に
    見られるようにする）。
  - stdout/stderr の ``/tmp/<script>.log`` への tee を*既定で有効*にする。再実行とエージェントの調査が楽に
    なる。``--silent`` で外す。極性が逆（app のように ``FACET_DEBUG`` で制御せず、既定でログを取る）なのは、
    相手の違いによる: スクリプトはまれに、対話的に動かし、app は動き続ける。

  app の CLI 自体（``facet view --open *`` など）は冪等で、DNC の broadcast なので、``--dry-run`` は要らない。
  そのログは、逆の理由で ``FACET_DEBUG`` で制御する（長く動く server で、既定では stderr は静か）。この規則が
  当たるのは repo の中の自動化で、app の表面には当たらない。

### ログ

- **`log` は sill の `LogKit` の `Log` で、`FacetCore` の [Logging.swift](Sources/FacetCore/Logging.swift) に
  ある**。adapter と view の module の両方が、層の規則を破らずに呼べるようにするためである。関数は 2 つ:
  ``log.line``（常に有効。AX の focus の食い違いのような、利用者に見える運用上のイベント用）と、``log.debug``
  （環境変数 ``FACET_DEBUG`` があるときだけ有効。run.sh はこれを設定する。brew / 素の ``open Facet.app`` は
  静かなまま）。
- **どちらも `/tmp/facet.log` に書く**。``FACET_DEBUG`` は stderr にも写すので、foreground の利用者は
  イベントをその場で見られ、不具合の報告では ``2>&1 | tee bug.log`` で取れる。debug でない実行は stderr に
  出さないので、background の ``facet &`` が、起動した shell を汚さない。
- **``log.debug`` を惜しまず使う**。場所は Controller / Adapter / EventSource の hot path である。無効のときの
  費用は、bool の判定 1 回である（メッセージは autoclosure なので、組み立てない）。view の側の handler
  （mouseMoved など）には入れない — 頻繁すぎて、gate があっても役に立たない。

### 設定

- **repo の root の `config.toml` が、正となるテンプレートである**。ユーザーは、これを `curl` で
  `~/.config/facet/config.toml` に置く（[README.md](README.md) の Install の節を見る）。**app は読むだけ
  である** — 決して書かず、例を自動で生成せず、実行時の上書きを disk に永続化しない。
  `FacetConfig.writeExampleIfMissing()` や、UserDefaults の theme の保存を再導入しない。facet が何をするかを
  知るためにユーザーが見るものを、このファイルだけにしておくために、どちらも意図して削除した。
  メモリ: [[config-default-behavior]]。
- **config.toml への、認めた唯一の書き込みは、起動時の `auto-promote` である**（t-hdxb、opt-in）。
  - `[config] export-path` を設定すると、facet は、セッション中の編集（改名 / isolate の match / layout /
    tag の語彙）のたびに、有効な設定の生きた **snapshot** を、その別のファイルに*自動で書き出す*。
    swift-toml-edit による局所的な書き込みで、config.toml には触れない。
  - `[config] auto-promote = true` なら、次の起動が、config.toml より厳密に新しい snapshot を config.toml に
    昇格させる（上書き + 読み込み）。だから、セッションの間の手での編集は、やはり勝つ（mtime の guard）。
  - これが「config.toml には決して書かない」の唯一の例外である: 起きるのは起動時に 1 回、opt-in のときだけ、
    より新しい snapshot からだけ。`reloadConfig` / watcher / `config --validate` は、今も決して書かない。
    `FacetConfig.load` は読み取り専用のままで、昇格は別の `bootstrapWithAutoPromote` にある。snapshot の
    writer は `ConfigSnapshot`（純粋）で、`Controller.markConfigDirty` が動かす。
    メモリ: [[config-default-behavior]]。
- **実行時の CLI の上書きは、セッション限りである**。`facet daemon --theme dracula` は、メモリの中の palette を入れ替え
  るが、永続化はしない。残すには `~/.config/facet/config.toml` を編集する。`view --open ...` も同じである（toggle
  するだけで、既定は変えない）。
- **読めないファイルは、丸ごと使わない**。TOML として読めない（UTF-8 でない、権限が無い、も同じ）ファイルから、
  facet は何も取らない（`FacetConfig.isRejected`）。一部だけを読むと、ユーザーが書いたものの半分で動くことに
  なる。hot reload では、効いている設定を保ち、`config: reload refused` をログに出す
  （`Controller.reloadConfig`）。起動時には保つ設定が無いので、直るまで、どの mac desktop も管理しない。
  auto-promote は、読めない snapshot を昇格させない。
- **TOML のキーはすべて、範囲外 / 未知の値を、拒否せずに既定値へ clamp する**。typo が layout を壊すことは
  決してない — ユーザーは、その 1 つのキーが既定値になるだけである。clamp は `FacetConfig` の `effective*`
  accessor にある。必ずこれを通して読み、生の Optional のフィールドは決して読まない。
- **CLAMP はほぼ黙って行い、DROP は黙らずに行う**（t-r5yz）。decode がするのは clamp だけではない。block を
  丸ごと捨てることもある（`match` の無い isolate desktop、適用するキーの無い `[[rule]]`、制約がゼロの
  `[[exclude]]`）。捨てた block は、既定値になった値とは違う: ユーザーが書いたのに、facet は何も残さなかった。
  そうした drop は、どれも次の 2 つのどちらかに出る:
  - **`FacetConfig.schemaWarnings`**: `configSpec` の表の規則（`required()`、`anyOfRequired`、`dependency`）を
    破った行と表。sill の decode は、これを黙って捨てる。`validate` が報告するからである。だから、
    `[desktop.N]` が規則を破ると、その `[[desktop.N.section]]` の行も一緒に落ちる。
  - **`FacetConfig.diagnostics`**: それ以外。行ごとの判定（[FacetConfig+Rows.swift](Sources/FacetCore/FacetConfig+Rows.swift)
    の `finish`）と、複数の表が要る判定（`resolveAliases` / `resolveRules` / `resolveDesktops`）が、
    `ConfigDiagnostic(.error, …)` を足す。残ったが無視したキーは `.warning` を足す。

  **severity はデータであって、制御の流れではない** — 2 つの利用者がこれを違うように読む。それが設計の
  すべてである:
  - **daemon**（`Controller.logConfigWarnings`）は、両方をログに出し、**それでも起動する**。壊れた設定の
    せいで起動しないことは決してない。
  - **`facet config --validate`** は、schema の違反と `.error` を **exit 1** に上げる。「facet はこのファイルを
    どう扱うか」に答えることだけが仕事のツールなので、desktop を捨てておいて「config valid」と言うのは嘘だった。

  decode の経路を足すときは、1 つの規則で分類する: **書いたのに失われた → `.error`。値を clamp した →
  `.warning`。** decoder は報告し、自分では `log.line` しない（それでは `FACET_DEBUG` のときに stderr に届く
  だけである。黙ってしまったのは、そのせいだった）。
- **廃止したキーは、黙らずに DROP する — フィールドを消すことは、キーを廃止することではない**（t-6rbc）。
  - 未知の TOML のキーを、decode は無視する。だから、model から消しただけのキーは、ユーザーのファイルからは
    消えない。行は残り、**別のもの**として decode し直される。`[[desktop.N.section]]` の
    `unassigned = true` が実例である。フィールドだけを外していたら、古い受け皿の行は黙って普通の workspace の
    セルに昇格していた。mac desktop に workspace が増え、どこにもメッセージが無いまま、ユーザーの layout が
    変わる。
  - そこで decoder は、廃止したキー用の分岐を残し、その行を捨てる: `SectionRow.finish` が、廃止したことを
    報告して nil を返す → `ConfigDiagnostic(.error)` → `config --validate` は 1 で終わる（両方の経路
    から。意味の診断は廃止したキーとして名指し、厳密な schema は未知のキーとして報告する）。daemon は、いつも
    どおり寛容である: ログに出して起動する。昇格させずに捨てるので、有効な workspace の土台も、以前と
    **バイト単位で同じ**に保たれる（`workspaceSubstrateSections` は、以前は受け皿を workspace の一覧から
    除いていた。削除したのは、その filter である）。
  - **キーを廃止するときのチェックリスト**: (1) `finish` でキーを照合し、行 / block を捨て、注記に task の id を
    書く。行を捨てなくても意味が変わらないキーなら、`configSpec` に `.rejected("key", "理由")` を置けば足りる
    （`[[desktop.N.tab]]` が実例）。(2) **すべての値**の扱いを、「同じ文面は、同じ workspace になる」で決める —
    捨てるのは `unassigned = true` の行だけである。`unassigned = false` の行は、受け皿だったことが無く、もとから
    workspace のセルなので、`.warning` を足して残す。捨てると、ユーザーの workspace が 1 つ消える。
    (3) **それをまた出力しうる writer を、すべて消す** — `unassigned` を書き戻していた `ConfigSnapshot` の
    分岐は、AUTO-PROMOTE ZOMBIE、つまり、廃止したキーが config.toml に自分で復活しうる唯一の道だった。
  - ここで黙るのは、考えうる最悪の答えである。無視したキーは、ユーザーに伝えなかった振る舞いの変更である。
- **TOML / CLI の表面を足すときは、裸のトップレベルより section の中を選ぶ**。新しい TOML の設定項目は、同じ
  キー（``color``、``size`` など）が section をまたいで繰り返されるとしても、名前のある ``[section]`` の下に
  置く。ほかの section が暗黙に引き継ぐ、裸のトップレベルのキーにはしない。そうすれば、どの section も
  自己完結した単位として読める（``[section]`` を grep すると、それに効く設定項目がすべて見える）。新しい CLI の
  option も同じ規則に従う: 全体のトップレベルのフラグにせず、効く先の動詞 / subcommand の下に置く。これは
  *want / better* であって、*must* ではない。既存の裸のキーを section に移すことは、読みやすさの得が明らか
  なら、許される破壊的変更である。ただし、この規則のためだけに refactor はしない。例 — 望ましい形:

  ```toml
  [foo]
  color = "red"
  length = "short"

  [bar]
  color = "red"
  size = "xl"
  ```

  避ける形:

  ```toml
  color = "red"

  [foo]
  length = "short"

  [bar]
  size = "xl"
  ```

### 作業の流れ

- **明示の OK なしに push しない**。品質を優先し、段階を踏む進め方をする（メモリ [[grid-view-work-style]]）。
  手元の commit は自由にしてよい。push / merge は、Tommy の go を待つ。
- **PR で進め、main に直接 push しない**（v1.0.0 から）。`main` には branch protection がある: merge には PR が
  要り、`build` + `lint` の status check が緑でなければならず（strict / 最新であること）、force-push と削除は
  止められる。`enforce_admins` は off なので、緊急の hotfix では maintainer が迂回できる。流れ: feature branch
  （`docs/` / `feat/` / `fix/` の prefix）→ push → `gh pr create --assignee @me` → squash-merge
  （`gh pr merge N --squash --delete-branch`）。誤って手元の `main` に commit したら、`git branch <topic>` で
  保存し、`git reset --hard origin/main` の後、その branch を PR にする。メモリ [[pr-conventions]] を見る。

## 慣習

- **commit メッセージ**: gitmoji 駆動 — `<:gitmoji:>[(<scope>)][!] <subject>`。先頭の `:code:` が型そのもので
  ある（Conventional の `<type>` の語は廃止した。昔の `<type>(scope):` の字句は、lint が受け入れて無視するので、
  古い履歴は今も通る）。仕様の全文:
  [CONTRIBUTING.md](https://github.com/akira-toriyama/.github/blob/main/CONTRIBUTING.md)。機械にとっての正は
  `glyph rules` である。手元の hook は、clone ごとに 1 回入れる: `glyph hook install`。
- **README は英語だけにする**（[README.md](README.md)）。fleet の
  [doc-consistency-policy](https://github.com/akira-toriyama/.github/blob/main/docs/doc-consistency-policy.md)
  に従う。ユーザーに見える振る舞いが変わったら更新する。
- ソースを編集したら、turn を終える前に **`swift build` が通らなければならない**。

## 参考資料

facet の API / architecture の決定のもとになった外部の資料 — Hexagonal/CA/DDD、commit の慣習、CLI の設計、
Swift/Apple、macOS platform、GitHub/CI、packaging、sandbox/VM。このファイルを軽く保つために外へ移した:
[docs/references.md](docs/references.md) を見る。どの項目にも、鮮度を示す `(reviewed YYYY-MM-DD)` の印がある
（メモリ `external-reference-selection`）。6 か月以上空いたら確かめ直す。

## ロードマップの board / task の管理

facet の task は、private repo [`akira-toriyama/projects`](https://github.com/akira-toriyama/projects) の
furrow board にある。運用の規則は、その
[CLAUDE.md](https://github.com/akira-toriyama/projects/blob/main/CLAUDE.md) である。
