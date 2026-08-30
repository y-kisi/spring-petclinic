#!/usr/bin/env bash
# Spring PetClinic ワンコマンド起動スクリプト
#
#   ./scripts/start.sh                  # H2 (インメモリ) で起動
#   PROFILE=mysql ./scripts/start.sh    # docker compose で MySQL を起動してから mysql プロファイルで起動
#   PROFILE=postgres ./scripts/start.sh # 同様に PostgreSQL
set -euo pipefail

PROFILE="${PROFILE:-h2}"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

REQUIRED_JAVA_VERSION=17

check_java() {
  if ! command -v java >/dev/null 2>&1; then
    echo "エラー: java が見つかりません。JDK ${REQUIRED_JAVA_VERSION} 以降をインストールしてください。" >&2
    exit 1
  fi

  local version_line major
  version_line="$(java -version 2>&1 | head -n 1)"
  major="$(printf '%s\n' "$version_line" | sed -n 's/.*version "\([0-9][0-9]*\).*/\1/p')"

  if [ -z "$major" ]; then
    echo "警告: Java のバージョンを判定できませんでした ($version_line)。処理を続行します。" >&2
    return
  fi

  if [ "$major" -lt "$REQUIRED_JAVA_VERSION" ]; then
    echo "エラー: Java ${REQUIRED_JAVA_VERSION} 以降が必要です (検出: $major)。" >&2
    exit 1
  fi

  echo "Java $major を使用します。"
}

start_database() {
  local service="$1"
  if ! command -v docker >/dev/null 2>&1; then
    echo "エラー: PROFILE=$service には docker が必要です。" >&2
    exit 1
  fi
  echo "docker compose で $service を起動します..."
  docker compose up -d "$service"
}

check_java

case "$PROFILE" in
  h2)
    echo "H2 (インメモリ DB) で起動します。"
    exec ./mvnw spring-boot:run
    ;;
  mysql | postgres)
    start_database "$PROFILE"
    echo "$PROFILE プロファイルで起動します。"
    exec ./mvnw spring-boot:run "-Dspring-boot.run.profiles=$PROFILE"
    ;;
  *)
    echo "エラー: 未対応の PROFILE '$PROFILE' です。h2 / mysql / postgres のいずれかを指定してください。" >&2
    exit 1
    ;;
esac
