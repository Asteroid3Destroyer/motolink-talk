# iPhone 向け SideStore 導入・自動更新マニュアル（完全無料）

> 🏍️ **友人へ共有する場合は、図解付きの [初心者向け・かんたん導入＆使い方ガイド（FRIEND_GUIDE.md）](./FRIEND_GUIDE.md) の利用をおすすめします！**

App Store を使わず、**完全0円**で「MotoLink Talk」を iPhone に入れて運用するための手順書です。
最初の1回だけ PC/Mac に繋げば、以降は **自宅の Wi-Fi 環境で自動更新** できます。

---

## 事前に用意するもの（全員0円）

1. **初回セットアップ用の PC（Windows または Mac）** ※仲間内の1台で順番に全員分設定してもOK
2. **サブの無料 Apple ID**（推奨：普段メインで使っている Apple ID ではなく、SideStore 専用の無料 Apple ID を1つ作成すると安心です）
   - ※新しく作成した場合は、あらかじめ iPhone の **App Store** でそのアカウントに一度サインインして無料アプリを1つ落とす等、利用規約への同意と **2ファクタ認証の有効化** を済ませておいてください。
3. **iPhone 側の事前準備**
   - iPhone に **パスコード** を設定しておく（未設定だとペアリングファイルが作れません）
   - App Store から **`LocalDevVPN`**（無料）をインストールしておく

---

## STEP 1：iPhone に SideStore を入れる（初回のみPC接続）

1. PC に **[iloader](https://sidestore.io)**（SideStore 公式インストーラ）をダウンロードして起動します。
2. iPhone と PC を USB ケーブルで接続し、iPhone のロックを解除して「このコンピュータを信頼」をタップします。
3. `iloader` で以下を実行します：
   - **「SideStore (Stable)」**（0.7.0系）を選択して iPhone にインストール
   - 続けて `iloader` の **「Manage Pairing File」→「SideStore」の横の「Place」**（または「Place in All Apps」）をクリックし、緑色で成功表示（`Pairing file placed successfully!`）が出ることを確認
4. iPhone で設定を行います：
   - **「設定」→「一般」→「VPNとデバイス管理」** → デベロッパ App の自分の Apple ID を選択して **「信頼」**
   - **「設定」→「プライバシーとセキュリティ」→「デベロッパモード」** を **ON**（再起動が求められます）

---

## STEP 2：SideStore で Apple ID にサインインする

> **ポイント**: Wi-Fi に接続し、**`LocalDevVPN` を開いて「Connect（ON）」** にした状態で進めます（他の VPN や広告ブロック VPN は OFF にしてください）。

### 通常のサインイン手順
1. **LocalDevVPN** を開いて **Connect** を ON にする（自宅等の Wi-Fi に接続）。
2. **SideStore** を開き、右下の **Settings**（またはログイン画面）からサブの Apple ID でサインインする。
3. 2段階認証を求められたら、届いた6桁コード（または「設定 → Apple Account → サインインとセキュリティ → 2ファクタ認証 → 確認コードを取得」）を入力する。
4. マイApp（My Apps）で SideStore の横にある **`7 DAYS`** を1回タップして初期リフレッシュを完了する。

### `-45063`（Pending ADI session）や `503` エラーでサインインできない場合
SideStore 0.7.0 では初期状態で「On-Device Anisette」が ON になっており、Apple 側の認証変更によりそのままではログインに失敗することがあります。その場合は以下の順に設定してからサインインしてください：

1. SideStore の **Settings** を **一番下までスクロール** し、**`ADVANCED SETTINGS` →「User Customizations」** を開く。
2. **「On-Device Anisette」を OFF** にする。
3. **SideStore を完全に終了（アプリスイッチャーで上にスワイプしてタスクキル）** して開き直す。
   - ※これで Settings 内に **`Anisette Servers`** が表示されるようになります。
4. **Settings →「Anisette Servers」** を開き、**`SideStore (New)`**（または `jkcoxson`）を選択して **「Enable Auto Rotation」を OFF** にする。
5. もう一度 **Settings → 一番下の「User Customizations」** を開き、以下2つを実行する：
   - **「Anisette Client Configuration」** → 一番下の **Remote Server Sync** にある **「Fetch」→「Save as Overrides」** をタップ
   - **「Reset adi.pb」** をタップ（※ヘッダー上書き設定を残すか聞かれたら残す）
6. **SideStore をもう一度完全に終了（タスクキル）** する（※メモリ上の `-45063` 保留セッションを消すため）。
7. **Wi-Fi ON ＋ `LocalDevVPN` ON（Connect）** の状態で SideStore を開き直し、Apple ID にサインインする。

---

## STEP 3：MotoLink Talk をインストールする

1. SideStore を開きます（`LocalDevVPN` が ON・Wi-Fi 接続中であることを確認）。
2. 下部タブの **「Sources（ソース）」** → 右上の **`+`** をタップします。
3. 以下の **ソースURL** を貼り付けて追加します：
   ```text
   https://github.com/Asteroid3Destroyer/motolink-talk/releases/latest/download/source.json
   ```
4. 表示された **「MotoLink Talk」** をタップし、**「無料（GET）」** を押してインストールします。
5. インストールが終わったら **`LocalDevVPN` は OFF に戻して構いません**（ツーリング中に ON にしておく必要はありません）。

---

## STEP 4：7日切れを防ぐ「自動更新」設定（推奨）

iPhone 標準の **「ショートカット」** アプリを使うと、寝ている間に自動で残り日数を 7日にリセットできます。

1. iPhone の **「ショートカット」** アプリ → 下部 **「オートメーション」** → **`+`**。
2. **「時刻」** を選択し、自宅 Wi-Fi にいる時間帯（例：**毎日 02:00**）に設定 → **「すぐに実行」** を選ぶ。
3. アクションで以下を順番に追加：
   1. `LocalDevVPN` の **「Connect」**
   2. **「待機」**（3秒）
   3. `SideStore` の **「Refresh All Apps」**
   4. `LocalDevVPN` の **「Disconnect」**
4. これで自宅 Wi-Fi に繋がっていれば毎日自動で更新されます。

> **ツーリング前日のチェック**
> 念のため前日の夜に SideStore を開いて、MotoLink Talk の横が **`7 DAYS`（または 5〜6 DAYS）** になっているか確認すると安心です。

---

## 緊急時の保険（もし集合場所で期限切れになっていたら）

もし iOS アップデート直後などで SideStore 更新が間に合わなかった場合は、**同じ通話サーバーのブラウザ参加ページ** を Safari で開いてください：

- `https://<あなたのサーバーURL>/join`

同じルームコードを入力すれば、アプリ版のメンバーとそのまま通話に合流できます（Safari 利用時は画面を消さずハンドルマウントでご利用ください）。
