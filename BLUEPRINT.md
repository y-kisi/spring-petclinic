# Spring PetClinic ブループリント

初めてこのリポジトリを触る開発者が、最小手順でビルド・起動できるようにするための手引きです。
記載しているコマンドと設定値は `pom.xml` / `docker-compose.yml` / `src/main/resources/application*.properties` / `k8s/*.yml` の実際の内容に基づいています。

## 1. 前提条件

| 項目 | 要件 | 備考 |
| --- | --- | --- |
| JDK | Java 17 以降 | `pom.xml` の `<java.version>17</java.version>` が要求バージョン |
| Git | 任意のバージョン | リポジトリの取得に使用 |
| Maven / Gradle | インストール不要 | 同梱のラッパー `./mvnw`(Windows は `mvnw.cmd`)/ `./gradlew` を使用 |
| Docker | MySQL / PostgreSQL プロファイル、コンテナイメージのビルド時のみ必要 | `docker compose` が使えること |
| kubectl | Kubernetes へデプロイする場合のみ | 任意のクラスタ(kind / minikube など) |

Spring Boot のバージョンは 3.5.0(`spring-boot-starter-parent`)です。

Java バージョンの確認:

```bash
java -version   # 17 以降であること
```

## 2. デフォルト(H2 インメモリ DB)での起動

追加のミドルウェアは不要です。以下のいずれかで起動します。

### 2.1 パッケージして jar を実行

```bash
./mvnw package
java -jar target/*.jar
```

### 2.2 Maven から直接起動(開発時に便利)

```bash
./mvnw spring-boot:run
```

起動後、ブラウザで <http://localhost:8080/> にアクセスします。

補足:
- デフォルトプロファイルの DB 設定は `application.properties` の `spring.datasource.url=jdbc:h2:mem:petclinic`(ユーザー `sa` / パスワードなし)です。
- スキーマとデータは `spring.sql.init.schema-locations` / `data-locations` により `classpath*:db/h2/schema.sql` と `classpath*:db/h2/data.sql` から起動時に投入されます(`database=h2`)。
- H2 コンソールは `spring.h2.console.enabled=false` のため無効化されています(README の記述とは異なり、既定では `/h2-console` は利用できません)。
- インメモリ DB なのでアプリを停止するとデータは失われます。

## 3. プロファイル別の起動

DB を切り替える場合は Spring プロファイルを指定します。プロファイル名は `docker-compose.yml` のサービス名と一致しています。

### 3.1 MySQL

```bash
docker compose up mysql        # 別ターミナルで起動(-d でバックグラウンド)
./mvnw spring-boot:run -Dspring-boot.run.profiles=mysql
```

- コンテナ: `mysql:9.2`、ポート `3306:3306`、DB `petclinic` / ユーザー `petclinic` / パスワード `petclinic`
  (root パスワードは環境変数 `MYSQL_ROOT_PASSWORD`、既定 `petclinic_root`)。
- アプリ側の接続設定は `application-mysql.properties`:
  `spring.datasource.url=${MYSQL_URL:jdbc:mysql://localhost/petclinic}`、
  ユーザー / パスワードは `${MYSQL_USER:petclinic}` / `${MYSQL_PASS:petclinic}`。
- スキーマ・データは `db/mysql/schema.sql`・`db/mysql/data.sql`(`database=mysql`)。SQL は冪等なので再起動しても安全です。

### 3.2 PostgreSQL

```bash
docker compose up postgres
./mvnw spring-boot:run -Dspring-boot.run.profiles=postgres
```

- コンテナ: `postgres:17.5`、ポート `5432:5432`、DB / ユーザー / パスワードはいずれも `petclinic`。
- アプリ側の接続設定は `application-postgres.properties`:
  `spring.datasource.url=${POSTGRES_URL:jdbc:postgresql://localhost/petclinic}`、
  `${POSTGRES_USER:petclinic}` / `${POSTGRES_PASS:petclinic}`。
- スキーマ・データは `db/postgres/schema.sql`・`db/postgres/data.sql`(`database=postgres`)。

jar から起動する場合は `java -jar target/*.jar --spring.profiles.active=mysql`(または `postgres`)のように指定します。

### 3.3 ワンコマンド起動スクリプト

`scripts/start.sh` が上記の手順をまとめています(既定は H2)。

```bash
./scripts/start.sh                 # H2
PROFILE=mysql ./scripts/start.sh   # docker compose up -d mysql してから mysql プロファイルで起動
PROFILE=postgres ./scripts/start.sh
```

## 4. コンテナイメージのビルド

`Dockerfile` はありません。Spring Boot の buildpack サポートを使います(Docker デーモンが必要)。

```bash
./mvnw spring-boot:build-image
```

生成されたイメージは `docker images` で確認し、`docker run -p 8080:8080 <image>` で起動できます。

## 5. Kubernetes へのデプロイ

```bash
kubectl apply -f k8s/db.yml
kubectl apply -f k8s/petclinic.yml
```

- `k8s/db.yml`: PostgreSQL(`postgres:17.5`)の Deployment / Service `demo-db` と、Service Binding 用の Secret `demo-db`
  (`type: servicebinding.io/postgresql`、DB `petclinic` / ユーザー `user` / パスワード `pass`)を作成します。
- `k8s/petclinic.yml`: `SPRING_PROFILES_ACTIVE=postgres` でアプリを起動し、Secret を `/bindings/secret` にマウントして
  `SERVICE_BINDING_ROOT` 経由で DB 接続情報を受け取ります。イメージは `dsyer/petclinic`。
- Service は `type: NodePort` で、Service のポート 80 → コンテナの **8080**(`targetPort: 8080`、コンテナポート名 `http`)に転送します。
  NodePort 番号は未指定のためクラスタが自動割り当てします。ローカルで確認する場合は次のようにポートフォワードするのが簡単です。

```bash
kubectl port-forward svc/petclinic 8080:80
# もしくは NodePort を確認する
kubectl get svc petclinic -o jsonpath='{.spec.ports[0].nodePort}'
```

- ヘルスチェックは `management.endpoint.health.probes.add-additional-paths=true` により追加される `/livez`(liveness)と `/readyz`(readiness)を使用します。

## 6. 動作確認

1. トップページ: <http://localhost:8080/> に PetClinic のホーム画面が表示される。
2. 主要画面: `/owners/find`(オーナー検索)、`/vets`(獣医一覧)。
3. Actuator(`management.endpoints.web.exposure.include=health,info` により `health` と `info` のみ公開):

```bash
curl http://localhost:8080/actuator/health   # {"status":"UP"}
curl http://localhost:8080/actuator/info
```

`health` 以外・`info` 以外のエンドポイント(`/actuator/env` など)は公開されていないため 404 になります。

## 7. テスト

```bash
./mvnw test        # 単体・結合テスト
./mvnw verify      # nohttp などのチェックを含む
```

MySQL の結合テストは Testcontainers、PostgreSQL の結合テストは Docker Compose を使うため、実行には Docker が必要です。
