#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build/Modules
flags=(-swift-version 6 -target arm64-apple-macosx15.0 -module-cache-path .build/Modules -warnings-as-errors)
app=RallyScope.app
extra=()
if [[ "${1:-}" == "--test" ]]; then
    app=.build/TestRallyScope.app
    extra=(-D INTEGRATION Tests/Exercise.swift Tests/Stub.swift)
else
    flags+=(-O)
fi
if [[ -e "$app" && ! -f "$app/Contents/MacOS/RallyScope" ]]; then
    echo "输出位置存在其他文件，已停止打包" >&2
    exit 1
fi
stage=$(mktemp -d .build/build.XXXXXXXX)
bundle="$stage/RallyScope.app"
resources="$bundle/Contents/Resources"
mkdir -p "$resources/Web" "$bundle/Contents/MacOS"
swiftc "${flags[@]}" App/{main,About,Cloud,Credential,Language,Media,Model,Schema,Session}.swift ${extra[@]+"${extra[@]}"} -o "$bundle/Contents/MacOS/RallyScope"
if [[ ! -e .build/RallyScope.icns || App/Icon.swift -nt .build/RallyScope.icns ]]; then
    swiftc "${flags[@]}" App/Icon.swift -o .build/renderIcon
    .build/renderIcon .build/RallyScope.icns
fi
cp .build/RallyScope.icns "$resources"
cp LICENSE.txt "$resources"
cp App/Info.plist "$bundle/Contents"
if [[ "${1:-}" == "--test" ]]; then
    plutil -replace CFBundleIdentifier -string local.sevchu.RallyScope.Integration "$bundle/Contents/Info.plist"
fi
# Bundle scripts and styles inline so WebKit needs no directory access.
awk '
  /<!-- STYLE -->/ {print "<style>"; while ((getline line < "App/Web/style.css") > 0) print line;print "</style>";next}
  /<!-- CODE -->/ {print "<script nonce=\"rally-local\">";while ((getline line < "App/Web/court.js") > 0) print line;while ((getline line < "App/Web/player.js") > 0) print line;print "</script>";next}
  {print}
' App/Web/index.html > "$resources/Web/index.html"
plutil -lint "$bundle/Contents/Info.plist"
codesign --force --sign - --timestamp=none "$bundle"
codesign --verify --deep --strict --verbose=2 "$bundle"
if [[ -e "$app" ]]; then mv "$app" "$stage/previous.app"; fi
if ! mv "$bundle" "$app"; then
    if [[ -e "$stage/previous.app" ]]; then mv "$stage/previous.app" "$app"; fi
    exit 1
fi
if [[ -d "$stage/previous.app" ]]; then
    /bin/rm -rf "$stage/previous.app"
fi
rmdir "$stage"
echo "Ready: $app"
