# All N5 Goals — design

## Intent
The Learning Path has one N5 goal today, "Introduce yourself", which the user reviewed and approved: Words → Kanji →
Patterns → Listen → Speak → Goal check, each goal a "can do" aim. The user wants every N5 lesson built this way, each
goal with its own aim, and every one of the 700 N5 words taught inside a goal, so finishing the path covers N5.

## Goals
- About 50 short goals (10–15 minutes each, like goal 1), one theme and one "can do" line each.
- Together they teach every N5 word of vocab.json, every pattern of grammar_n5.json and every N5 kanji of
  kanji.json, each exactly once.
- Goals are ordered so each one's patterns build on earlier ones (です before ます before て-form before た-form).
- Each goal keeps the step order and screens of goal 1, including hints, romaji and reading reveal.

## Non-goals
- N4–N1 goals, placement for learners who already know N5, and the level exam (later, separate).
- Grouping goals into units on the Learn screen (add only if 51 cards feel too long).
- Grandfather おじいさん: the dataset only has it under the wrong kanji 伯父/叔父, so it is dropped, not added.

## Anti-goals
- Losing progress on goal 1: its id, words, kanji, patterns and sentences stay as they are.
- A goal that feels like a word list with no aim, or so long it never feels finished.
- Teaching a wrong meaning: a wrong gloss gets asked in quizzes, so known bad glosses are fixed first.

## Approaches
- **A. About 50 small goals, ~14 words each (picked).** Narrow themes so words fit their goal; every goal keeps the
  six steps; 1–4 new patterns per goal. Costs about 500 hand-written sentences, and some late goals have few words.
- **B. 20 goals of ~35 words, three word lessons each.** Fewer sentences (~200), but long goals and many words forced
  into themes they do not fit. Not picked.
- **C. 20 goals of core words plus "word packs" for the rest.** Fastest, but word packs have no aim, which is what the
  user asked to avoid. Not picked.

## Design

### The goal list
51 goals, below. Checked by script: 682 words, 82 patterns and 79 kanji, each used once.
- "Words" counts distinct `word|reading` pairs with a meaning, so the 700 rows become 682.
- 11 dataset duplicates are dropped:
  - キロ|キログラム, キログラム|キロ, キロ|キロメートル, キロメートル|キロ
  - じゃ|じゃあ, じゃあ|じゃ
  - そうして|そして, そして|そうして
  - 誰|だれか
  - 伯父|おじいさん, 叔父|おじいさん
- Words shown without a reading in the table are matched by word.
- In data, a word with two readings in vocab.json is written `word|reading`.

Kanji go where they fit the theme. 16 goals teach no kanji, and those goals skip the Kanji step.

| # | Goal | Can do | Patterns | Kanji | Words |
|---|---|---|---|---|---|
| 1 | Introduce yourself | Say your name, where you are from and what you do. | desu, dewa-arimasen, ka, no | 日 本 人 名 学 生 | あなた 医者 学生 国 仕事 先生 大学 名前 人 私 (10) |
| 2 | Your family | Name the people in your family and ask who someone is. | mo, dare | 父 母 | 兄 姉 妹 お母さん 奥さん 伯父 叔父 お父さん 弟 お兄さん お姉さん おばあさん 伯母さん 叔母さん 家族 兄弟 誰 どなた 両親 私 (20) |
| 3 | What is this? | Ask what something is and answer yes or no. | kore-sore-are, nan-nani | 何 | あれ いいえ ええ かぎ 傘 かばん これ 財布 それ 時計 どれ 何 何 はい 箱 本 眼鏡 物 (18) |
| 4 | Colours | Point at things and say their colour. | kono-sono-ano | 白 | 青 青い 赤 赤い あの 色 いろいろ 黄色 黄色い 黒 黒い この 白 白い その 茶色 どの 緑 (18) |
| 5 | Count to ten | Count from zero to ten and give a phone number. | ne | 一 二 三 四 五 | 一 九 九 五 三 四 四 七 七 十 ゼロ 電話 二 八 番号 零 六 (17) |
| 6 | How many? | Ask how many there are and count things and people. | counters, dake | 六 七 八 九 十 | いくつ 五つ 大勢 九つ 少し 全部 たくさん 七つ 半分 一つ 一人 二つ 二人 三つ 六つ 八つ 四つ (17) |
| 7 | Prices | Ask what something costs and understand the answer. | ikura, yo | 百 千 万 円 | いくら 売る お金 買い物 買う ください 千 高い 百 万 店 八百屋 安い (13) |
| 8 | Where is it? | Ask where a place or thing is and point the way. | koko-soko-asoko, doko | 右 左 | あそこ あちら あっち お手洗い ここ こちら こっち そこ そちら そっち トイレ どこ 所 どちら どっち 辺 (16) |
| 9 | Around town | Say what is in your town and where. | ni-arimasu | 東 西 | 映画館 駅 喫茶店 銀行 公園 交番 大使館 建物 デパート 図書館 病院 ホテル 町 郵便局 レストラン (15) |
| 10 | Where people are | Say where people and animals are. | ni-imasu | 上 下 中 | 犬 上 後ろ 下 外 そば 近く 動物 隣 鳥 中 猫 左 ペット 前 右 向こう 横 (18) |
| 11 | Days of the week | Name the days and say when something happens. | ni-time | 月 火 水 木 金 土 | あさって 明日 一昨日 火曜日 昨日 今日 金曜日 月曜日 水曜日 土曜日 日曜日 毎日 木曜日 休み (14) |
| 12 | Telling the time | Tell the time and say from when until when. | kara-made | 今 時 間 半 | 朝 今 午後 午前 時間 ちょうど 初め 始め 半 晩 昼 夕方 夜 (13) |
| 13 | Your day | Say what you do every day. | masu, masen | 毎 午 | あびる あまり いつも 起きる お風呂 シャワー する 食べる 時々 寝る 飲む ふろ 毎朝 毎晩 やる よく (16) |
| 14 | Yesterday | Say what you did and did not do. | mashita, masen-deshita | 休 | 終る 今朝 今晩 散歩 洗濯 掃除 テレビ ニュース 始まる 働く 勉強 休む 昨夜 ラジオ (14) |
| 15 | Going places | Say where you go, come and return, and when. | e-direction, itsu | 行 来 校 | 家 行く いつ 会社 帰る 学校 来る 今週 先週 出かける 出る 入る 毎週 また 行く 来週 (16) |
| 16 | Getting around | Say how you travel and who you meet. | de-means, ni-au-noru | 車 電 | 会う 歩く 降りる かかる 切符 車 自転車 自動車 タクシー 地下鉄 着く 電車 乗る 走る バス 飛行機 (16) |
| 17 | Making plans | Invite a friend and answer an invitation. | to-with, mashou, masen-ka | 友 | 遊ぶ いかが 一緒 映画 結構 さあ じゃ じゃあ それでは では どうぞ どうも 友達 パーティー (14) |
| 18 | Meals | Say what you eat and where. | wo, de-place | 食 | 朝御飯 お弁当 牛肉 果物 御飯 魚 食堂 卵 とり肉 肉 パン 晩御飯 昼御飯 豚肉 野菜 夕飯 (16) |
| 19 | Drinks and snacks | Order drinks and snacks, or say you want nothing. | ya, nanimo | — | 飴 お菓子 お酒 お茶 カレー 牛乳 紅茶 コーヒー 砂糖 塩 しょうゆ 食べ物 飲み物 バター 水 (15) |
| 20 | How it tastes | Say how food tastes. | i-adjective | — | 熱い 甘い おいしい お皿 カップ 辛い 切る コップ スプーン ちゃわん 作る 冷たい ナイフ 温い はし フォーク まずい 料理 (18) |
| 21 | Likes | Say what you like and dislike. | ga-suki | 大 | 嫌 歌 歌う 絵 音楽 嫌い 好き スポーツ 大好き レコード (10) |
| 22 | Languages | Say what you are good at and what you understand. | ga-jouzu, ga-wakarimasu | 語 話 | 言う 意味 英語 書く 漢字 聞く 言葉 上手 話 話す 下手 読む 分かる (13) |
| 23 | Describing things | Describe the size and shape of things. | i-adjective-negative, adjective-noun | 長 小 | 新しい 厚い 薄い 大きい 大きな 重い 軽い こんな 狭い 小さい 小さな 長い 広い 太い 古い 細い 丸い 円い 短い (19) |
| 24 | Describing places | Say what a place is like. | na-adjective, na-adjective-negative | — | 明い 危ない 煩い 汚い きれい 暗い 静か 大切 賑やか 便利 村 有名 りっぱ (13) |
| 25 | The weather | Talk about today's and tomorrow's weather. | deshou | 天 雨 | 暖かい 暑い 雨 風 曇り 曇る 差す 寒い 涼しい 空 たぶん 天気 晴れ 晴れる 吹く 降る 雪 (17) |
| 26 | Seasons and trips | Say how a trip or a season was. | katta, deshita | 山 川 | 秋 池 海 川 河 木 去年 今年 咲く 楽しい 夏 夏休み 花 春 冬 山 来年 (17) |
| 27 | Your home | Describe your home. | donna | 入 出 | アパート 入口 エレベーター 階段 家庭 玄関 台所 出口 戸 ドア 庭 部屋 窓 門 廊下 (15) |
| 28 | Things at home | Say what is in your room, and what is not. | ga-but | — | いす 花瓶 ストーブ せっけん 机 テープ テーブル テープレコーダー 電気 ベッド 本棚 ラジカセ ラジオカセット 冷蔵庫 (14) |
| 29 | Clothes | Say what clothes you want. | hoshii | — | 上着 靴 靴下 コート シャツ スカート ズボン スリッパ セーター 背広 ネクタイ ハンカチ 服 帽子 ポケット 欲しい ボタン 洋服 ワイシャツ (19) |
| 30 | Weekend plans | Say what you want to do and where you go to do it. | tai, ni-iku | 見 | カメラ 写真 撮る 登る 暇 フィルム 見せる 旅行 見る (9) |
| 31 | Shopping | Buy things by weight and size, and ask who sells what. | to-and, question-ga | — | キロ キログラム キロメートル グラム 次 ほか メートル (7) |
| 32 | Asking for things | Ask someone to do something for you. | te-kudasai | — | 上げる 入れる 置く 返す 貸す 借りる 頼む ちょっと 取る 待つ もう一度 持つ ゆっくりと 呼ぶ 渡す (15) |
| 33 | At the post office | Send a letter, step by step. | te-kara | 書 | 切手 出す 手紙 荷物 葉書 貼る 封筒 ポスト (8) |
| 34 | Right now | Say what people are doing right now. | te-imasu-now | 聞 読 | 洗う かける 着る 雑誌 締める 新聞 座る 立つ 並ぶ 並べる 脱ぐ 歯 はく 磨く (14) |
| 35 | Where you live and work | Say where you live, where you work, and what you know. | te-imasu-state | — | おまわりさん 警官 結婚 自分 知る 住む 生徒 勤める 皆さん みんな 留学生 (11) |
| 36 | In class | Ask if you may do something in class. | te-mo-ii | 先 | 鉛筆 紙 教室 クラス 消す 答える コピーする 辞書 質問 字引 授業 ノート ページ ペン ボールペン 万年筆 (16) |
| 37 | Homework and tests | Say what you must and need not do. | nakereba-narimasen, nakute-mo-ii | — | 教える 覚える 作文 宿題 テスト 習う 文章 難しい 問題 易しい 練習 忘れる (12) |
| 38 | House rules | Say what is not allowed, and ask people not to do it. | te-wa-ikemasen, nai-de-kudasai | — | 開く 開ける 押す 消える 閉まる 閉める 吸う たばこ つける 灰皿 引く マッチ (12) |
| 39 | Your body | Name parts of the body and describe someone. | kute-de | — | 足 頭 おなか 体 口 声 背 手 鼻 耳 目 若い (12) |
| 40 | Feeling sick | Say what is wrong, why, and give advice. | ta-hou-ga-ii, kara-because | 気 | 痛い 風邪 薬 元気 困る 死ぬ 丈夫 大丈夫 疲れる 病気 (10) |
| 41 | Directions | Give and follow directions. | te-sequence | 北 南 | 方 角 北 交差点 先 たて 地図 止まる 西 橋 東 曲る まっすぐ 道 南 渡る (16) |
| 42 | Before and after | Say what you do before and after something. | mae-ni, ato-de | 前 後 | 後 一日 そうして そして それから 年 一月 (7) |
| 43 | Experiences | Say what you have and have not done. | ta-koto-ga-aru | 国 外 | 生まれる 一昨年 外国 外国人 さ来年 初めて 二十歳 (7) |
| 44 | Days out | List a few things you did on a day out. | tari-tari | 年 | 五日 カレンダー 九日 今月 先月 誕生日 一日 十日 七日 二十日 二日 毎月 毎月 毎年 毎年 三日 六日 八日 四日 来月 (20) |
| 45 | When I was a child | Talk about when you were a child. | toki | 子 男 女 | 男 男の子 大人 女 女の子 子供 (6) |
| 46 | Comparing | Compare two things. | yori, no-hou-ga | 高 | 多い 遅い 少ない 近い 強い 遠い 早い 速い 低い 弱い より ほう (12) |
| 47 | The best | Say which is the best and ask which one is more. | ichiban, dochira | — | いちばん 同じ たいへん 違う とても もっと (6) |
| 48 | Not yet | Say what you have already done and not done yet. | mada-te-imasen, mou | — | すぐに 無くす まだ もう (4) |
| 49 | Changes | Say how things change. | naru | — | ある 居る 要る だんだん 使う なる (6) |
| 50 | Can do | Say what you can and cannot do. | koto-ga-dekiru | — | 泳ぐ ギター できる 飛ぶ 鳴く 弾く プール (7) |
| 51 | Opinions | Say what you think of something and why. | kedo, dou, doushite | — | いい よい 忙しい おもしろい かわいい しかし つまらない でも どう どうして なぜ など ほんとう 悪い (14) |

### Data
- Goals move from Dart to `assets/data/path_n5.json` (the existing `shortcut:` note in path_goals.dart says to).
  One object per goal, in order, with the fields PathGoal has today:
  - `id`: `goal-n5-<slug>`; goal 1 keeps `goal-n5-intro`.
  - `title`, `canDo`.
  - `words`: entries of vocab.json, written `word|reading` when the word has two entries.
  - `kanji`: a list of `{kanji, meaning, words: [[word, reading], [word, reading]]}`.
  - `grammar`: pattern ids.
  - `sentences`: `[{ja, romaji, en}]`.
- Each kanji gets a short English meaning, which kanji.json lacks, and two example words containing it, N5 words
  where possible. The first example word is the one the quizzes ask.
- Each goal has 10 sentences for Listen and Speak, in the format grammar_n5.json uses:
  - `{漢字|かな}` furigana;
  - `/` chunk breaks in `ja` and `romaji`, matching one to one.
- A goal's sentences use its own words and patterns and earlier goals' ones.

### Fixes to vocab.json before writing goals
These N5 glosses are wrong or missing. Fix them with a small override map in tool/build_vocab_asset.py, then
rebuild:

| Entry | Now | Should be |
|---|---|---|
| 見る 観る | (no meaning) | to see; to look; to watch |
| なる | to bear fruit | to become |
| はく | count; earl | to put on (shoes, trousers) |
| あまり | remainder | not very (with a negative) |
| 差す | to shine | to put up (an umbrella) |
| はし | bridge | chopsticks |

The 見る entry's word is the odd `見る 観る`; the override also sets its word to `見る`.

### Code changes
- `goalSteps` leaves out the Kanji step when a goal has no kanji.
- `_GoalCard` counts each goal's own steps, not `StepKind.values.length`.
- `buildGoalCheck` asks no kanji question for such goals and fills the check from the other kinds.
- Kanji meaning distractors come from every N5 goal's kanji meanings, not only the goal's own. One or two kanji
  cannot make four options.
- Goals stay open in any order, as today; only the steps inside a goal unlock in order.

### Tests
- Every goal resolves its words, kanji and patterns in the data.
- Across goals, every N5 word unit, pattern and kanji is used exactly once.
- Every sentence parses: furigana braces are well formed, and `ja` and `romaji` have the same number of chunks.
- The existing hint leak test runs over every goal. Its 日本 check moves to goal 1 only.
- Every goal check and kanji quiz builds 4 distinct options per question.

## Left to the builder
- Wording of each goal's "can do" line and the English meanings, within the table's aims.
- The 10 sentences per goal, and which two example words each kanji shows.
- Moving a word between neighbouring goals when a sentence needs it, as long as the coverage test still passes.

## Calls I made (check these)
- 51 goals, with themes and order as in the table.
- Goals stay unlocked in any order.
- A goal without kanji skips the Kanji step rather than borrowing an unrelated kanji.
- 11 duplicate rows dropped.
- 6 glosses fixed.
- Sentences are checked by tests for format only. Whether the Japanese sounds natural needs a human reader.
