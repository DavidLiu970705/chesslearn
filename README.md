# chesslearn

開源（GPLv3）的西洋棋學習 App，一套 Flutter 程式碼同時支援 **Windows / macOS / Linux 桌面** 與 **Android**。

核心是一個學習迴圈：**匯入你的對局 → 引擎分析找出弱點 → 推給你對應的開局複習與戰術題**。

## 第一版功能

| 分頁 | 內容 |
| --- | --- |
| 開局 › 開局庫 | 約 3,800 條具名變化（Lichess chess-openings，CC0），可依「第一步（1.e4 / 1.d4 / 1.c4 / 1.Nf3 / 其他）」「對稱 / 非對稱」「目的（古典中心、超現代、兵牆系統、棄兵、穩健、尖銳）」組合篩選與搜尋 |
| 開局 › 開局樹 | 逐步走棋瀏覽：理論延續、Lichess 線上／大師資料庫的**出現率與勝率**、你自己對局在該局面的戰績、你開局庫中經過這裡的變化 |
| 開局 › 我的課程 | 收藏或自創開局／棄兵，自由加標籤組成課程，可切換清單或樹狀圖；**間隔重複練習**（App 走對手、你走自己的著法） |
| 開局 › 我的開局統計 | 從匯入對局自動長出的個人開局樹，分執白／執黑，每個分支顯示盤數與勝和負比例 |
| 對局 | 輸入 chess.com 帳號匯入近期對局；內建 Stockfish 逐步分析，標出不精確／錯誤／漏著、雙方準確率、平均損失、開／中／殘局準確率、評估曲線、每步最佳著法箭頭；可把該盤開局一鍵存入課程 |
| 戰術 | Lichess 題庫（CC0）依主題出題（捉雙、牽制、底線殺、殘局…），離線時改用內建題目 |
| 數據 | 依顏色／時限的戰績、等級分走勢、三階段準確率趨勢、優勢轉換率、劣勢抵抗力、各階段每盤漏著數，並依弱點推薦練習主題 |
| 分析 | 自由分析棋盤，Stockfish 即時前三條變化與評估條 |

雲端同步預留了 `SyncService` 介面（`lib/core/sync/`），目前資料只存在本機；下一步接 Firebase。

## 開發

```bash
flutter pub get
flutter test          # 單元、畫面與 Stockfish 整合測試（整合測試需系統裝 stockfish，否則自動略過）
flutter run -d windows   # 或 linux / macos / Android 裝置
```

- 內建引擎來自 [`stockfish_chess_engine`](https://pub.dev/packages/stockfish_chess_engine)（Stockfish 17，GPLv3），**第一次建置時會從 tests.stockfishchess.org 下載 NNUE 神經網路檔**，請在有網路的環境建置。
- 桌面版可在「設定」指定外部 UCI 引擎路徑（例如較新的 Stockfish）。
- Lichess 開局統計目前需要登入權杖：到 <https://lichess.org/account/oauth/token> 建一個（不用勾任何權限），貼到「設定」。
- GitHub Actions 會跑 analyze、測試，並建出 Android APK 與 Windows 版供下載。

## 程式結構

```
lib/
  core/            與畫面無關、可單元測試的邏輯
    engine/        UCI 協定解析、引擎佇列、Stockfish 啟動
    analysis/      準確率／失誤分類（Lichess 公式）、逐步分析
    chesscom/      chess.com 公開 API 匯入
    openings/      開局資料庫、分類規則、開局樹、課程與間隔重複、Lichess explorer
    puzzles/       題目模型、Lichess 題庫、解題狀態機
    stats/         個人數據統計
    storage/ sync/ 本機儲存、雲端同步介面
  features/        各分頁畫面
assets/openings/   lichess-org/chess-openings TSV
```

## 授權與資料來源

- 本專案：GPLv3（因內建 Stockfish）
- 開局名稱與變化：[lichess-org/chess-openings](https://github.com/lichess-org/chess-openings)（CC0）
- 戰術題：[Lichess puzzle database](https://database.lichess.org/#puzzles)（CC0）
- 棋盤與規則：[chessground](https://pub.dev/packages/chessground)、[dartchess](https://pub.dev/packages/dartchess)（GPLv3，Lichess）
- 對局資料：[chess.com Published-Data API](https://www.chess.com/news/view/published-data-api)（唯讀、免金鑰；不使用 chess.com 的棋子、棋盤或音效素材）
