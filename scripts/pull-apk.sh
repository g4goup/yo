#!/usr/bin/env bash
# 一条命令：等最近一次 Build APK 跑完，把 APK 下载到本地并打印路径。
#
#   scripts/pull-apk.sh                        当前仓库（在 clone 目录里跑）
#   scripts/pull-apk.sh <owner>/<repo>          指定 fork
#   scripts/pull-apk.sh --branch my-ui          只看某条分支的最新一次
#   scripts/pull-apk.sh --out ./apk             指定下载目录（默认 ./apk）
#   scripts/pull-apk.sh --no-wait               不等待，直接取当前最新一次的结果
#
# 前置：gh（GitHub CLI）已安装并登录 —— gh auth login
set -euo pipefail

REPO=""
BRANCH=""
OUT="./apk"
WAIT=1

while [ $# -gt 0 ]; do
  case "$1" in
    --branch) BRANCH="${2:?--branch 需要值}"; shift 2 ;;
    --out)    OUT="${2:?--out 需要值}"; shift 2 ;;
    --no-wait) WAIT=0; shift ;;
    -h|--help)
      sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'
      exit 0 ;;
    *) REPO="$1"; shift ;;
  esac
done

command -v gh >/dev/null 2>&1 || {
  echo "没找到 gh。Windows 上先装：" >&2
  echo "  winget install --id GitHub.cli -e" >&2
  echo "然后登录（浏览器里完成）：gh auth login" >&2
  exit 1
}

if [ -z "$REPO" ]; then
  REPO=$(gh repo view --json nameWithOwner -q .nameWithOwner)
fi

WF="build-apk.yml"

# fork 里的 workflow 默认是禁用的，不启用就不会被 push 触发。已启用时该调用也不报错。
gh workflow enable "$WF" --repo "$REPO" >/dev/null 2>&1 || true

list_args=(--repo "$REPO" --workflow "$WF" --limit 1 --json databaseId,conclusion,status,headBranch,createdAt)
[ -n "$BRANCH" ] && list_args+=(--branch "$BRANCH")

ID=$(gh run list "${list_args[@]}" -q '.[0].databaseId' 2>/dev/null || true)
if [ -z "$ID" ] || [ "$ID" = "null" ]; then
  echo "这个仓库里还没有 Build APK 的运行记录。先 push 一个改动到 apps/android 或 core，或在网页上点 Run workflow。" >&2
  exit 1
fi

echo "run: https://github.com/$REPO/actions/runs/$ID"

if [ "$WAIT" = 1 ]; then
  # 已完成时立即返回；进行中则等它结束。
  gh run watch "$ID" --repo "$REPO" --interval 20 --exit-status >/dev/null || true
fi

CONCLUSION=$(gh run view "$ID" --repo "$REPO" --json conclusion -q .conclusion)
if [ "$CONCLUSION" != "success" ]; then
  echo "这次运行没有成功（conclusion=${CONCLUSION:-未结束}）。看失败日志：" >&2
  echo "  gh run view $ID --repo $REPO --log-failed" >&2
  exit 1
fi

rm -rf "$OUT"
mkdir -p "$OUT"
gh run download "$ID" --repo "$REPO" -D "$OUT"

APK=$(find "$OUT" -name '*.apk' -type f | head -1 || true)
if [ -z "$APK" ]; then
  echo "artifact 已下载到 $OUT，但里面没有 .apk。看日志：gh run view $ID --repo $REPO --log" >&2
  exit 1
fi

echo
echo "APK 已就绪：$APK"
ls -lh "$APK"
echo
echo "装到手机：adb install -r \"$APK\""