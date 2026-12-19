#!/bin/bash
# 用当前 build/MH Space Pro.app 发布 GitHub Release：打包 DMG -> 创建/覆盖 Release -> 上传附件 -> 写说明。
# 若 Release 已存在则覆盖资产并更新说明；不存在则新建。可重复执行。
set -uo pipefail
cd "$(dirname "$0")"

# 可传入版本号覆盖默认值：./release-dmg.sh 1.0.1
VERSION="${1:-1.4.0}"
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
    "macOS 多窗格文件管理器（Finder 增强型替代），一个窗口内可并排浏览 1~4 个目录。\n\n"
    "### 系统要求（必读）\n"
    "- **仅支持 Apple Silicon（arm64）Mac**：M1 / M2 / M3 / M4 及后续机型，**Intel Mac 无法运行**。\n"
    "- **最低系统版本：macOS 26.0**（二进制 `minos = 26.0`，低于该版本无法启动）。\n"
    "- 未做 Apple 开发者签名与公证：首次打开请**右键 App → 打开**，或到「系统设置 → 隐私与安全性」里点「仍要打开」。\n"
    "- 内置 `7zz` 仅 arm64。\n\n"
    "### 本次更新（1.4.0）\n\n"
    "**新增**\n"
    "- **右键菜单「移动到相邻窗格」**：把选中的项目剪切到相邻窗格的当前目录，菜单标题与二级菜单随布局自动变化。左右双窗格为「移动到右侧窗格 / 移动到左侧窗格」，上下双窗格为「移动到下方窗格 / 移动到上方窗格」；一侧有两个窗格时（左一右二、左二右一、四窗格），双窗格的一侧展开二级菜单「移动到右侧上方窗格」「移动到右侧下方窗格」（左右相反同理）。单窗格布局没有这一项，也不设快捷键。\n"
    "- 该功能的安全策略：每个项目先完整复制到目标目录，逐项核对（文件比字节数，文件夹比结构与每个文件大小）通过后才删除源文件；覆盖同名项目时先复制到隐藏临时名，核对通过才替换；中途闪退、取消或出错，源文件都还在。\n"
    "- 同名冲突按类型分别询问：文件为「覆盖」「跳过此文件」「取消移动」，文件夹为「合并」「跳过此文件夹」「取消移动」（合并＝把源文件夹内容移进目标同名文件夹，里面同名项目逐项再问）。\n"
    "- **整体界面缩放 `⌘+` / `⌘-` / `⌘0`**：文件名字号、图标大小、列表行高与侧边栏一起缩放，10% 一档、范围 75%–175%，倍数会记住；菜单入口在「显示 → 放大界面 / 缩小界面 / 实际大小」。\n\n"
    "**修复**\n"
    "- 左侧外接磁盘卷容量全部显示 0 G（ExFAT / NTFS / SMB 卷上 `volumeAvailableCapacityForImportantUsage` 返回 0 而非 nil），现在回落取普通可用容量，实测 / 120 G、KIOXIA 47 G、1T 205 G、backup-disk1 584 G。\n"
    "- 偏好设置「右键菜单」页说明文字压在卡片边框上的错位排版。\n\n"
    "**文档**\n"
    "- README 新增「移动到相邻窗格」章节（含各布局菜单文案对照表与安全策略），`CHANGELOG.md` 补 1.4.0 与 1.3.0 完整条目。\n\n"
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
