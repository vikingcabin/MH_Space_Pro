#!/bin/bash
# 用当前 build/MH Space Pro.app 发布 GitHub Release：打包 DMG -> 创建/覆盖 Release -> 上传附件 -> 写说明。
# 若 Release 已存在则覆盖资产并更新说明；不存在则新建。可重复执行。
set -uo pipefail
cd "$(dirname "$0")"

# 可传入版本号覆盖默认值：./release-dmg.sh 1.0.1
VERSION="${1:-1.2.2}"
TAG="v${VERSION}"
REPO="vikingcabin/MH_Space_Pro"
APP="build/MH Space Pro.app"
DMG="dist/MH_Space_Pro-${VERSION}-macos-arm64.dmg"
STAGE="$(mktemp -d)/stage"
API="https://api.github.com/repos/${REPO}"
REL_JSON="/tmp/mh_space_pro-release.json"
UP_JSON="/tmp/mh_space_pro-upload.json"
BODY_JSON="/tmp/mh_space_pro-body.json"

[ -d "$APP" ] || { echo "缺少 $APP，请先执行 ./build.sh"; exit 1; }
BUILT_VER=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")
[ -n "$BUILT_VER" ] || { echo "无法读取产物版本号"; exit 1; }
if [ "$BUILT_VER" != "$VERSION" ]; then
  echo "产物版本 ${BUILT_VER}，发布版本 ${VERSION}（打包时改写 DMG 内的 Info.plist，不改源码）"
fi

# Release 说明（新建/覆盖都用同一份，保证覆盖后说明也是最新的）
VERSION="$VERSION" python3 - > "$BODY_JSON" <<'PYEOF'
import json, os
v = os.environ["VERSION"]
body = (
    "## MH Space Pro " + v + "\n\n"
    "macOS 三窗格文件管理器（Finder 增强型替代）。\n\n"
    "### 系统要求（必读）\n"
    "- **仅支持 Apple Silicon（arm64）Mac**：M1 / M2 / M3 / M4 及后续机型，**Intel Mac 无法运行**。\n"
    "- **最低系统版本：macOS 26.0**（二进制 `minos = 26.0`，低于该版本无法启动；在 macOS 27.3 上构建与验证）。\n"
    "- 未做 Apple 开发者签名与公证：首次打开请**右键 App → 打开**，或到「系统设置 → 隐私与安全性」里点「仍要打开」。\n"
    "- 内置 `7zz` 仅 arm64，Intel 机器上压缩/解压不可用（与本版本无关，仅作说明）。\n\n"
    "### 本次更新（1.2 → 1.2.2）\n\n"
    "**修复**\n"
    "- 浅色模式残留灰黑区块：顶部全局工具条、窗格路径栏（面包屑条）、窗格按钮组、路径编辑框描边在切到浅色后仍停在深色。根因是 `withAlphaComponent(...).cgColor` 会在调用瞬间把语义色按当时外观烘焙成固定 RGB，现改为在目标外观内解析后再叠加透明度。\n"
    "- Dock 右键「退出」与 `⌘Q` 退不掉（只能 ⌥ 强制退出）：此前退出请求被改写成「隐藏到后台」。现在用户主动退出一律真正结束进程；只关闭窗口仍隐藏后台、截图热键继续可用。\n"
    "- 应用菜单补上标准 `⌘Q`「退出 MH Space Pro」项。\n"
    "- Finder / Dock 中 App 显示为空白通用图标：包内 icns 正常，属 LaunchServices / Finder 图标缓存未刷新，`build.sh` 收尾已自动 `touch` + `lsregister -f`。\n"
    "- 偏好设置里快捷键／修饰键录制框、截图编辑器分隔线在浅色下的取色问题。\n\n"
    "**变更**\n"
    "- 「隐藏常用后缀名」默认关闭：默认完整显示文件后缀。\n\n"
    "**文档**\n"
    "- 新增 `CHANGELOG.md`，逐版本记录新增／变更／修复；README 的版本号规则与更新日志同步维护。\n\n"
    "完整历史见仓库内 `CHANGELOG.md`。"
)
print(json.dumps({"body": body}))
PYEOF

echo "==> 1/3 打包 DMG"
mkdir -p dist "$STAGE"
cp -R "$APP" "$STAGE/"
STAGED_APP="$STAGE/$(basename "$APP")"
if [ "$BUILT_VER" != "$VERSION" ]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$STAGED_APP/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $VERSION" "$STAGED_APP/Contents/Info.plist"
  codesign --force --sign - "$STAGED_APP" >/dev/null 2>&1 || true
fi
ln -sfn /Applications "$STAGE/Applications"
rm -f "$DMG"
# diskutil 在部分环境下会以 13 退出但镜像已生成，因此以文件是否出现为准
diskutil image create from "$STAGE" --format UDZO --volumeName "MH Space Pro $VERSION" "$DMG" >/dev/null 2>&1
[ -f "$DMG" ] || { echo "DMG 创建失败"; exit 1; }
if ! hdiutil verify "$DMG" >/dev/null 2>&1; then
  echo "DMG 校验失败，已中止（不要上传损坏的镜像）"; exit 1
fi
cp "$DMG" "build/$(basename "$DMG")"
echo "    $(basename "$DMG")  $(stat -f "%z" "$DMG") 字节，校验通过（已同时放到 build/）"

echo "==> 2/3 创建/覆盖 Release"
TOKEN=$(printf "protocol=https\nhost=github.com\n\n" | git credential-osxkeychain get 2>/dev/null | sed -n 's/^password=//p')
[ -n "$TOKEN" ] || { echo "取不到 GitHub token（git credential-osxkeychain）"; exit 1; }
# 不同网络环境下代理对 HTTP 版本的兼容性会变：先探测默认的 HTTP/2，失败再退回 HTTP/1.1
CURL_AUTH=(-H "Authorization: token ${TOKEN}" -H "Accept: application/vnd.github+json" -H "Cache-Control: no-cache")
if curl -sS -o /dev/null --max-time 12 -I https://api.github.com >/dev/null 2>&1; then
  CURL=(curl -sS "${CURL_AUTH[@]}")
else
  CURL=(curl -sS --http1.1 "${CURL_AUTH[@]}")
fi

# 代理可能缓存 /releases/tags/<tag> 的响应并返回别的 tag，导致资产传错 Release。
# 改为拉列表后按 tag_name 精确匹配，并二次校验。
REL_LIST="/tmp/mh_space_pro-release-list.json"
"${CURL[@]}" "${API}/releases?per_page=100&t=$(date +%s)" -o "$REL_LIST"
python3 - "$REL_LIST" "$TAG" > "$REL_JSON" <<'PY'
import json, sys
data = json.load(open(sys.argv[1]))
tag = sys.argv[2]
print(json.dumps(next((r for r in data if r.get("tag_name") == tag), {})))
PY
if python3 -c "import json,sys; d=json.load(open('$REL_JSON')); sys.exit(0 if d.get('tag_name')=='$TAG' and 'id' in d else 1)"; then
  RID=$(python3 -c "import json;print(json.load(open('$REL_JSON'))['id'])")
  echo "    Release ${TAG} 已存在 (id ${RID})，覆盖资产"
  for AID in $(python3 -c "import json;[print(a['id']) for a in json.load(open('$REL_JSON'))['assets']]"); do
    CODE=$("${CURL[@]}" -o /dev/null -w "%{http_code}" -X DELETE "${API}/releases/assets/${AID}")
    echo "    删除旧资产 ${AID} -> HTTP ${CODE}"
  done
else
  echo "    Release ${TAG} 不存在，新建"
  VERSION="$VERSION" python3 - "$BODY_JSON" > /tmp/mh_space_pro-new-release.json <<'PY'
import json, sys, os
body = json.load(open(sys.argv[1]))["body"]
print(json.dumps({"tag_name": "v" + os.environ["VERSION"], "name": "MH Space Pro " + os.environ["VERSION"], "body": body, "draft": False, "prerelease": False}))
PY
  "${CURL[@]}" -X POST -H "Content-Type: application/json" --data-binary @/tmp/mh_space_pro-new-release.json \
    "${API}/releases" -o "$REL_JSON" || { echo "创建 Release 失败"; cat "$REL_JSON"; exit 1; }
  RID=$(python3 -c "import json;print(json.load(open('$REL_JSON'))['id'])") || { echo "解析 Release id 失败"; cat "$REL_JSON"; exit 1; }
  echo "    新建 Release ${TAG} (id ${RID})"
fi

CODE=$("${CURL[@]}" -o "$UP_JSON" -w "%{http_code}" -X POST \
  -H "Content-Type: application/octet-stream" --data-binary @"$DMG" \
  "https://uploads.github.com/repos/${REPO}/releases/${RID}/assets?name=$(basename "$DMG")")
echo "    上传 -> HTTP ${CODE}"
python3 -c "
import json
d=json.load(open('$UP_JSON'))
print('    新资产', d.get('id'), d.get('size'), '字节')
" || { echo "上传失败："; cat "$UP_JSON"; exit 1; }

echo "==> 3/3 更新说明"
CODE=$("${CURL[@]}" -o /dev/null -w "%{http_code}" -X PATCH "${API}/releases/${RID}" \
  -H "Content-Type: application/json" --data-binary @"$BODY_JSON")
echo "    说明 -> HTTP ${CODE}"

rm -rf "$(dirname "$STAGE")"
echo "完成：https://github.com/${REPO}/releases/tag/${TAG}"
