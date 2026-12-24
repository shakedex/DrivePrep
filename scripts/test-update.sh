#!/bin/zsh
# Lets version 2026.1.0 update itself to 2026.1.1 from a feed on this Mac, then checks that a changed feed is refused.
# Both are demo copies with their own bundle ID, so no drive and none of your settings is touched.
# macOS keeps a small settings file for each, named com.shakedex.DrivePrep.selftest.*
set -e
cd "${0:A:h}/.."
work=$(mktemp -d)
base=com.shakedex.DrivePrep.selftest
bin=$PWD/.build/artifacts/sparkle/Sparkle/bin
trap 'kill $(jobs -p) 2>/dev/null; rm -rf $work; true' EXIT

VERSION=2026.1.0 OUT=$work/base ./scripts/build-app.sh > $work/build.log 2>&1 || { tail -30 $work/build.log; exit 1 }

# prepare <name> <port>: an old copy, and a feed with a newer one.
prepare() {
    local dir=$work/$1 plist=$work/$1/new/DrivePrep.app/Contents/Info.plist
    mkdir -p $dir/feed
    ditto $work/base $dir/new
    plutil -replace CFBundleIdentifier -string $base.$1 $plist
    plutil -replace SUFeedURL -string http://localhost:$2/appcast.xml $plist
    plutil -insert LSEnvironment -json '{"DRIVEPREP_DEMO":"1","DRIVEPREP_TEST_UPDATES":"1"}' $plist
    plutil -insert NSAppTransportSecurity -json '{"NSAllowsLocalNetworking":true}' $plist
    # Nobody is here to click Install.
    plutil -replace SUAllowsAutomaticUpdates -bool YES $plist
    plutil -insert SUAutomaticallyUpdate -bool YES $plist
    ditto $dir/new $dir/old
    for key in CFBundleVersion CFBundleShortVersionString; do plutil -replace $key -string 2026.1.1 $plist; done
    for copy in new old; do codesign --force --sign - $dir/$copy/DrivePrep.app 2>/dev/null; done
    ditto -c -k --keepParent $dir/new/DrivePrep.app $dir/feed/DrivePrep-2026.1.1.zip
    $bin/generate_appcast --maximum-deltas 0 --download-url-prefix http://localhost:$2/ -o $dir/feed/appcast.xml $dir/feed > /dev/null
}
version() { plutil -extract CFBundleVersion raw $work/$1/old/DrivePrep.app/Contents/Info.plist 2>/dev/null || true }
asked() { grep -q "GET /$2" $work/$1/server.log }

# run <name> <port> <file>: opens the old copy until it asked for the file, then quits it. Sparkle installs once it has quit.
run() {
    python3 -m http.server $2 --bind 127.0.0.1 --directory $work/$1/feed > $work/$1/server.log 2>&1 & local server=$!
    DRIVEPREP_DEMO=1 DRIVEPREP_TEST_UPDATES=1 $work/$1/old/DrivePrep.app/Contents/MacOS/DrivePrep > $work/$1/app.log 2>&1 & local app=$!
    for _ in {1..60}; do asked $1 $3 && break; sleep 0.5; done
    sleep 5
    kill $app; wait $app 2>/dev/null || true
    for _ in {1..16}; do [[ $(version $1) == 2026.1.1 ]] && break; sleep 0.5; done
    kill $server
    asked $1 $3 || { echo "✘ $1: never asked for $3"; cat $work/$1/app.log; return 1 }
}

accepts() {
    run good 8793 DrivePrep-2026.1.1.zip || return 1
    [[ $(version good) == 2026.1.1 ]] || { echo "✘ Still $(version good)"; cat $work/good/app.log; return 1 }
    codesign --verify --strict --deep $work/good/old/DrivePrep.app || return 1
    echo "✔ 2026.1.0 updated itself to 2026.1.1"
}
refuses() {
    sed -i '' 's/2026\.1\.1</2026.1.2</g' $work/changed/feed/appcast.xml
    run changed 8794 appcast.xml || return 1
    [[ $(version changed) == 2026.1.0 ]] && ! asked changed DrivePrep || { echo "✘ It accepted a changed feed"; return 1 }
    echo "✔ A changed feed is refused"
}
prepare good 8793
prepare changed 8794
accepts & a=$!
refuses & b=$!
wait $a; first=$?
wait $b && [[ $first == 0 ]]
