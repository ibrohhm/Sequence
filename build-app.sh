#!/bin/sh
# Builds Sequence.app (unsigned, personal use) from the SwiftPM executable; no Xcode needed.
set -e
cd "$(dirname "$0")"
VERSION=$(tr -d "[:space:]" < VERSION)
swift build -c release
APP=build/Sequence.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/SequenceApp" "$APP/Contents/MacOS/Sequence"
cp App/Resources/plantuml.jar App/Resources/PLANTUML_VERSION App/Resources/marked.min.js App/Resources/outline.js App/Resources/markdown.js App/Resources/markdown.css App/Resources/diagram-context.js App/Resources/flow.html App/Resources/flow.js App/Resources/flow.css App/Resources/AppIcon.icns App/Resources/AppIcon-Dark.png App/Resources/AppIcon-Tinted.png "$APP/Contents/Resources/"
cp -R App/Resources/Templates "$APP/Contents/Resources/"
# Sequence MCP server and the sync skill, bundled so a new Mac can register them from the app (onboarding step 3).
command -v npm >/dev/null || { echo "npm not found: install Node 22.5 or newer (brew install node) to bundle the MCP server" >&2; exit 1; }
node -e 'const [a,b]=process.versions.node.split(".").map(Number); process.exit(a>22||(a===22&&b>=5)?0:1)' \
    || { echo "Node $(node --version) is too old: the MCP server needs 22.5 or newer" >&2; exit 1; }
( cd mcp
  [ -d node_modules ] || npm ci --silent
  if [ ! -f dist/index.js ] || [ -n "$(find src -name '*.ts' -newer dist/index.js | head -1)" ]; then npm run build --silent; fi )
STAGE=build/mcp-stage
rm -rf "$STAGE" && mkdir -p "$STAGE"
cp -R mcp/dist mcp/skills mcp/package.json mcp/package-lock.json "$STAGE/"
( cd "$STAGE" && npm ci --omit=dev --ignore-scripts --silent )
cp -R "$STAGE" "$APP/Contents/Resources/mcp"
# Self-contained Java runtime (jlink'd from the installed JDK), so the app needs no Java on the target Mac.
JRE=build/jre
if [ ! -x "$JRE/bin/java" ]; then
    JLINK="$(/usr/libexec/java_home 2>/dev/null)/bin/jlink"
    [ -x "$JLINK" ] || JLINK="$(ls /opt/homebrew/opt/openjdk/bin/jlink /usr/local/opt/openjdk/bin/jlink 2>/dev/null | head -1)"
    [ -x "$JLINK" ] || { echo "jlink not found: install a JDK (brew install openjdk) to bundle Java" >&2; exit 1; }
    rm -rf "$JRE"
    "$JLINK" --add-modules java.base,java.desktop,java.logging,java.prefs,java.scripting,java.xml,jdk.unsupported \
        --strip-debug --no-header-files --no-man-pages --compress=zip-6 --output "$JRE"
fi
cp -R "$JRE" "$APP/Contents/Resources/jre"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Sequence</string>
<key>CFBundleIdentifier</key><string>local.plantuml-studio</string>
<key>CFBundleExecutable</key><string>Sequence</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>$VERSION</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || echo "warning: ad-hoc codesign failed" >&2
echo "$APP"
