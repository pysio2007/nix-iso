#!/usr/bin/env bash
# 汇总构建结果，输出 Markdown（CI 写进 $GITHUB_STEP_SUMMARY）。
# 环境变量（都可缺省，缺省时对应部分省略）：
#   RESULT              nix build 的 result 链接
#   BOOT_TEST_LOGS      启动测试输出目录（含 results.md）
#   BUILD_SECONDS       构建耗时   TEST_SECONDS  测试耗时
#   BUILD_OUTCOME / TEST_OUTCOME  对应步骤的结果（success / failure / skipped）
#   ISO_ARTIFACT_URL / LOGS_ARTIFACT_URL  产物下载链接
#   CACHE_RESTORED      恢复的本地构建缓存 key（未命中为空）
#   CACHE_STATS         保存后的缓存规模
set -uo pipefail

duration() { [ -n "${1:-}" ] && printf '%dm%02ds' $(($1 / 60)) $(($1 % 60)) || printf -- '-'; }
icon() { case ${1:-} in success) echo "✅" ;; failure | cancelled) echo "❌" ;; *) echo "⏭️" ;; esac; }

echo "## Akaere's NixOS Live CD"
echo

iso=""
[ -n "${RESULT:-}" ] && iso=$(ls "$RESULT"/iso/*.iso 2>/dev/null | head -n 1)
if [ -n "$iso" ]; then
  echo "| | |"
  echo "| --- | --- |"
  echo "| ISO | \`$(basename "$iso")\` |"
  echo "| SHA-256 | \`$(sha256sum "$iso" | cut -d' ' -f1)\` |"
  [ -n "${ISO_ARTIFACT_URL:-}" ] && echo "| Download | [ISO artifact]($ISO_ARTIFACT_URL) |"
  [ -n "${LOGS_ARTIFACT_URL:-}" ] && echo "| Boot test logs & screenshots | [boot-test-logs]($LOGS_ARTIFACT_URL) |"
  echo
fi

echo "### Pipeline"
echo
echo "| Step | Result | Time |"
echo "| --- | --- | --- |"
echo "| Build | $(icon "${BUILD_OUTCOME:-}") ${BUILD_OUTCOME:-skipped} | $(duration "${BUILD_SECONDS:-}") |"
echo "| Boot tests | $(icon "${TEST_OUTCOME:-}") ${TEST_OUTCOME:-skipped} | $(duration "${TEST_SECONDS:-}") |"
echo
if [ -n "${CACHE_RESTORED:-}" ]; then
  echo "Local build cache: restored \`$CACHE_RESTORED\`${CACHE_STATS:+, saved $CACHE_STATS}."
else
  echo "Local build cache: no previous cache${CACHE_STATS:+, saved $CACHE_STATS}."
fi
echo

if [ -f "${BOOT_TEST_LOGS:-}/results.md" ]; then
  echo "### Boot tests"
  echo
  cat "$BOOT_TEST_LOGS/results.md"
  echo
fi

if [ -n "$iso" ]; then
  cat "$RESULT/report/image.md"
  echo
  cat "$RESULT/report/versions.md"
  echo
  echo "<details><summary>Packages</summary>"
  echo
  cat "$RESULT/report/packages.md"
  echo
  echo "</details>"
fi
