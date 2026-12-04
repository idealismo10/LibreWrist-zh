#!/usr/bin/env bash
# 把上游 LibreStatic/LibreWrist 的更新同步到本镜像仓库。
# 用法：./sync-upstream.sh
set -euo pipefail

UPSTREAM_URL="https://github.com/LibreStatic/LibreWrist.git"
BRANCH="${BRANCH:-main}"

if ! git remote | grep -qx upstream; then
  git remote add upstream "$UPSTREAM_URL"
fi

git fetch upstream --prune
git fetch origin --prune 2>/dev/null || true

# 未提交的改动直接拒绝，避免污染镜像
if ! git diff --quiet || ! git diff --cached --quiet; then
  echo "工作区有未提交的改动，请先提交或 stash。" >&2
  exit 1
fi

git checkout "$BRANCH"
git rebase "upstream/$BRANCH"
git push github "$BRANCH"
git push gitee "$BRANCH"
echo "同步完成：$(git log --oneline -1)"
