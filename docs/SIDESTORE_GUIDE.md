# iPhone 向け SideStore 導入・自動更新マニュアル（完全無料）

App Store を使わず、**完全0円**で「MotoLink Talk」を iPhone に入れて運用するための手順書です。
最初の1回だけ PC/Mac に繋げば、以降は **自宅の Wi-Fi 環境で自動更新** できます。

---

## 事前に用意するもの（全員0円）

1. **初回セットアップ用の PC（Windows または Mac）** ※仲間内の1台で順番に全員分設定してもOK
2. **サブの無料 Apple ID**（推奨：普段メインで使っている Apple ID ではなく、SideStore 専用の無料 Apple ID を1つ作成すると安心です）
3. **iPhone 側の事前準備**
   - App Store から **`LocalDevVPN`**（無料）をインストールしておく

---

## STEP 1：iPhone に SideStore を入れる（初回のみPC接続）

1. PC に **[iloader](https://sidestore.io)**（SideStore 公式インストーラ）をダウンロードして起動します。
2. iPhone と PC を USB ケーブルで接続し、iPhone 側で「このコンピュータを信頼」をタップします。
3. `iloader` の案内に従って以下を実行します：
   - **SideStore** を iPhone にインストール
   - **ペアリングファイル（`.mobiledevicepairing`）** を生成して iPhone に保存
4. iPhone で設定を行います：
   - **「設定」→「一般」→「VPNとデバイス管理」** → デベロッパ App の自分の Apple ID を選択して **「信頼」**
   - **「設定」→「プライバシーとセキュリティ」→「デベロッパモード」** を **ON**（再起動が求められます）
5. **LocalDevVPN** アプリを開いて **Connect（接続）** を ON にします。
6. **SideStore** を開き、サブの Apple ID でログインして、マイAppの **`7 DAYS`** を1回タップして初期リフレッシュを完了します。

---

## STEP 2：MotoLink Talk をインストールする

1. SideStore を開きます（`LocalDevVPN` が ON・Wi-Fi 接続中であることを確認）。
2. 下部タブの **「Sources（ソース）」** → 右上の **`+`** をタップします。
3. 管理者が共有した **ソースURL** を貼り付けて追加します：
   ```text
   https://github.com/<あなたのユーザー名>/<リポジトリ名>/releases/latest/download/source.json
   ```
4. 表示された **「MotoLink Talk」** をタップし、**「無料（GET）」** を押してインストールします。
5. インストールが終わったら **`LocalDevVPN` は OFF に戻して構いません**（ツーリング中に ON にしておく必要はありません）。

---

## STEP 3：7日切れを防ぐ「自動更新」設定（推奨）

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
