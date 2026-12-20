#!/bin/bash
# 用当前 build/MH Space Pro.app 发布 GitHub Release：打包 DMG -> 创建/覆盖 Release -> 上传附件 -> 写说明。
# 若 Release 已存在则覆盖资产并更新说明；不存在则新建。可重复执行。
set -uo pipefail
cd "$(dirname "$0")"

# 可传入版本号覆盖默认值：./release-dmg.sh 1.0.1
VERSION="${1:-1.12.1}"
TAG="v${VERSION}"
REPO="vikingcabin/MH_Space_Pro"
APP="build/MH Space Pro.app"
DMG="dist/MHSpacePro-${VERSION}-macos-arm64.dmg"
STAGE="$(mktemp -d)/stage"
API="https://api.github.com/repos/${REPO}"
REL_JSON="/tmp/mhspacepro-release.json"
UP_JSON="/tmp/mhspacepro-upload.json"
BODY_JSON="/tmp/mhspacepro-body.json"

[ -d "$APP" ] || { echo "缺少 $APP，请先执行 ./build.sh"; exit 1; }
BUILT_VER=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")
[ -n "$BUILT_VER" ] || { echo "无法读取产物版本号"; exit 1; }
if [ "$BUILT_VER" != "$VERSION" ]; then
  echo "产物版本 ${BUILT_VER}，发布版本 ${VERSION}（打包时改写 DMG 内的 Info.plist，不改源码）"
fi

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

# Release 说明（新建/覆盖都用同一份，保证覆盖后说明也是最新的）；放在打包之后，好把镜像校验值写进去
DMG_SHA=$(shasum -a 256 "$DMG" | awk '{print $1}')
NOTES_FILE="dist/notes-${VERSION}.md" VERSION="$VERSION" DMG_SHA="$DMG_SHA" python3 - > "$BODY_JSON" <<'PYEOF'
import json, os
v = os.environ["VERSION"]
sha = os.environ["DMG_SHA"]
notes_path = os.environ.get("NOTES_FILE", "")
notes = open(notes_path, encoding="utf-8").read().strip() if notes_path and os.path.exists(notes_path) else "详细改动见仓库内 `CHANGELOG.md`。"
body = (
    "## MH Space Pro " + v + "\n\n"
    "macOS 多窗格文件管理器（Finder 增强型替代），一个窗口内可并排浏览 1~4 个目录，"
    "自带 7-Zip 压缩解压、压缩密码库、侧栏文件预览与空格快速查看。\n\n"
    "### 系统要求（必读）\n"
    "- **仅支持 Apple Silicon（arm64）Mac**：M1 / M2 / M3 / M4 及后续机型，**Intel Mac 无法运行**。\n"
    "- **最低系统版本：macOS 26.0**（二进制 `minos = 26.0`，低于该版本无法启动）。\n"
    "- 未做 Apple 开发者签名与公证：首次打开请**右键 App → 打开**，或到「系统设置 → 隐私与安全性」里点「仍要打开」。\n"
    "- 未给「完全磁盘访问」时，受保护目录（如「下载」「桌面」「文稿」与外接卷）会显示为空，这是系统限制，不是程序错误。\n\n"
    "### 本次更新（" + v + "）\n\n"
    + notes + "\n\n"
    "### 数据与配置位置\n"
    "- 偏好设置：`io.github.vikingcabin.mhspacepro`（`UserDefaults`）\n"
    "- 目录大小缓存：`~/Library/Application Support/MH Space Pro/`\n"
    "- 压缩密码库：`~/Library/Application Support/MH Space Pro/Vault/archive-passwords.vault`\n"
    "- NAS 挂载点：`~/Library/Application Support/MHSpace.NAS/`（每个共享一个子目录）；NAS 密码存钥匙串，服务名 `MHSpace.NAS`\n\n"
    "### 已知问题\n"
    "- 采用 ad-hoc 签名，**重新编译后「完全磁盘访问」授权会失效**，需要在系统设置里把本 App 删掉再重新添加。\n"
    "- 系统没有对应 QuickLook 生成器的格式（例如未装第三方插件的 `.7z`、无后缀文件），空格预览只显示系统图标与文件信息。\n\n"
    "### 校验\n"
    "- `" + os.path.basename("MHSpacePro-" + v + "-macos-arm64.dmg") + "`\n"
    "  SHA-256：`" + sha + "`\n\n"
    "完整历史见仓库内 `CHANGELOG.md`。"
)
print(json.dumps({"body": body}))
PYEOF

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
REL_LIST="/tmp/mhspacepro-release-list.json"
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
  VERSION="$VERSION" python3 - "$BODY_JSON" > /tmp/mhspacepro-new-release.json <<'PY'
import json, sys, os
body = json.load(open(sys.argv[1]))["body"]
print(json.dumps({"tag_name": "v" + os.environ["VERSION"], "name": "MH Space Pro " + os.environ["VERSION"], "body": body, "draft": False, "prerelease": False}))
PY
  "${CURL[@]}" -X POST -H "Content-Type: application/json" --data-binary @/tmp/mhspacepro-new-release.json \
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
