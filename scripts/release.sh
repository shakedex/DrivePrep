#!/bin/zsh
# Makes the signed, notarized disk image and the update feed in dist/release.
#   ./scripts/release.sh             rehearsal: everything except publishing
#   ./scripts/release.sh --publish   also creates the GitHub release and updates the website
# The version is the top heading of CHANGELOG.md. While that says Unreleased, a rehearsal uses the next free one.
# Needs on this Mac: a Developer ID Application certificate, the notarytool profile below, and Sparkle's key in the keychain.
# For the website: Bun, Node and a Cloudflare login (cd site && bunx wrangler login).
set -e
cd "${0:A:h}/.."
repo=shakedex/DrivePrep
team=N67345KMS8
notary=${NOTARY_PROFILE:-luna-notary}
website=on   # on: publishing a release also puts the new version on the website
stop() { echo "✘ $1" >&2; exit 1 }
step() { echo "• $1" }

publish=
[[ $1 == --publish ]] && publish=1
[[ $# -eq 0 || -n $publish ]] || stop "Unknown option: $1"

# MARK: What is released

git fetch -q --tags origin
[[ -z $(git status --porcelain) ]] || stop "There are changes that are not committed"
sha=$(git rev-parse HEAD)
month=$(date +%Y.%-m)
heading=$(grep -m1 '^## ' CHANGELOG.md | cut -c4-)
if [[ $heading == Unreleased ]]; then
    last=$(git tag -l "v$month.*" | sed 's/.*\.//' | sort -n | tail -1)
    version=$month.$(( ${last:--1} + 1 ))
else
    version=$heading
fi
[[ $version =~ '^20[0-9]{2}\.([1-9]|1[0-2])\.(0|[1-9][0-9]*)$' ]] || stop "Not a YEAR.MONTH.N version: $version"
tag=v$version
[[ -z $(git tag -l $tag) ]] || stop "$tag is already released"
newest=$(git tag -l 'v20*' | cut -c2- | sort -t. -k1,1n -k2,2n -k3,3n | tail -1)
[[ -z $newest || $(print -l $newest $version | sort -t. -k1,1n -k2,2n -k3,3n | tail -1) == $version ]] \
    || stop "$version is older than $newest"
notes=$(awk '/^## /{n++; next} n==1' CHANGELOG.md)
[[ -n ${notes//[[:space:]]/} ]] || stop "CHANGELOG.md says nothing about $version"

if [[ -n $publish ]]; then
    [[ $heading != Unreleased ]] || stop "Name the version in CHANGELOG.md first: ## $version"
    [[ $(git branch --show-current) == main && $sha == $(git rev-parse origin/main) ]] || stop "Not on the main branch as it is on GitHub"
    [[ $(gh repo view $repo --json visibility -q .visibility) == PUBLIC ]] || stop "$repo is private, so nobody could download the app or its updates"
    [[ $(gh run list -R $repo -w ci.yml -c $sha --json conclusion -q '.[0].conclusion') == success ]] || stop "CI is not green for $sha"
fi
identity=$(security find-identity -v -p codesigning | sed -n "s/.*\"\(Developer ID Application: .*($team)\)\"/\1/p" | head -1)
[[ -n $identity ]] || stop "No Developer ID Application certificate for $team"

# MARK: Build

out=dist/release
app=$out/DrivePrep.app
dmg=$out/feed/DrivePrep-$version.dmg
rm -rf $out
mkdir -p $out/feed $out/image
step "DrivePrep $version from ${sha:0:7}"
./test.sh > $out/test.log 2>&1 || { tail -40 $out/test.log; stop "Tests failed" }
step "Tests passed"
VERSION=$version SIGN_IDENTITY=$identity OUT=$out ./scripts/build-app.sh > $out/build.log 2>&1 || { tail -40 $out/build.log; stop "Build failed" }
step "Signed by ${identity#*: }"

notarize() {
    local reply=$(xcrun notarytool submit $1 --keychain-profile $notary --wait --timeout 30m --output-format json)
    if [[ $(plutil -extract status raw - <<< $reply) != Accepted ]]; then
        echo $reply
        xcrun notarytool log $(plutil -extract id raw - <<< $reply) --keychain-profile $notary || true
        stop "Apple did not accept ${1:t}"
    fi
}
ditto -c -k --keepParent $app $out/app.zip
notarize $out/app.zip
xcrun stapler staple -q $app
step "App notarized"

ditto $app $out/image/DrivePrep.app
ln -s /Applications $out/image/Applications
hdiutil create -quiet -volname DrivePrep -srcfolder $out/image -format UDZO $dmg
codesign --sign "$identity" --timestamp $dmg
notarize $dmg
xcrun stapler staple -q $dmg
step "Disk image notarized"

# MARK: Check what people will get

spctl -a -t open --context context:primary-signature $dmg || stop "Gatekeeper refuses the disk image"
mount=$(mktemp -d)
hdiutil attach -quiet -readonly -nobrowse -mountpoint $mount $dmg
{
    spctl -a -t exec $mount/DrivePrep.app || stop "Gatekeeper refuses the app"
    xcrun stapler validate -q $mount/DrivePrep.app || stop "The app has no ticket, so it would not open offline"
    found=$(plutil -extract CFBundleVersion raw $mount/DrivePrep.app/Contents/Info.plist)
    [[ $found == $version ]] || stop "The app says $found"
} always {
    hdiutil detach -quiet $mount
}
step "Gatekeeper accepts it"

print -r -- $notes > ${dmg:r}.md
.build/artifacts/sparkle/Sparkle/bin/generate_appcast --maximum-deltas 0 --embed-release-notes \
    --link https://github.com/$repo --download-url-prefix https://github.com/$repo/releases/download/$tag/ \
    -o $out/feed/appcast.xml $out/feed > $out/feed.log 2>&1 || { cat $out/feed.log; stop "No update feed" }
for part in "<sparkle:version>$version<" 'sparkle:edSignature=' '>com.shakedex.DrivePrep<' '<!-- sparkle-signatures'; do
    grep -qF -- "$part" $out/feed/appcast.xml || stop "The update feed lacks $part"
done
step "Update feed signed"

if [[ -z $publish ]]; then
    echo "\nRehearsal done, nothing was published.\n$dmg\n$(shasum -a 256 $dmg | cut -d' ' -f1)"
    exit
fi

# MARK: Publish

# As a draft first, so nobody sees a release without its files. Publishing it creates the tag.
gh release create $tag -R $repo --draft --target $sha --title "DrivePrep $version" --notes-file ${dmg:r}.md $dmg $out/feed/appcast.xml
gh release edit $tag -R $repo --draft=false --latest
curl -sfL https://github.com/$repo/releases/latest/download/appcast.xml | cmp - $out/feed/appcast.xml \
    || stop "Published, but the update feed is not the new one yet. Check it again in a minute"
step "Published: https://github.com/$repo/releases/tag/$tag"

if [[ $website == on ]]; then
    # The build reads the release from GitHub and stops if that is not the one just published.
    (cd site && bun install --frozen-lockfile && RELEASE=$version GITHUB_TOKEN=$(gh auth token) bun run deploy) > $out/website.log 2>&1 \
        || { tail -20 $out/website.log; stop "The release is out, but the website still offers the one before. Update it with: cd site && bun run deploy" }
    step "Website offers $version"
fi
