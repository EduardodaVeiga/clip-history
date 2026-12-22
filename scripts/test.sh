#!/bin/zsh
# With only the Command Line Tools installed, plain `swift test` exits 0 without running anything: the Testing framework
# is outside the default search path. This adds the path and calls the test helper directly.
# Each suite (and each pasteboard test, since reading text in images is slow) runs in its own process, side by side; fails unless every suite reports passing tests.
cd "${0:A:h}/.." || exit 1
dev=/Library/Developer/CommandLineTools/Library/Developer
swift build --build-tests -Xswiftc -F -Xswiftc $dev/Frameworks -Xlinker -F -Xlinker $dev/Frameworks \
  -Xlinker -rpath -Xlinker $dev/Frameworks -Xlinker -rpath -Xlinker $dev/usr/lib 2>&1 | grep -E "error|warning:|Build complete"
[[ $pipestatus[1] -eq 0 ]] || exit 1
helper=/Library/Developer/CommandLineTools/usr/libexec/swift/pm/swiftpm-testing-helper
bundle=$PWD/.build/debug/ClipHistoryPackageTests.xctest/Contents/MacOS/ClipHistoryPackageTests
logs=$(mktemp -d); failed=0
suites=(ClassifierTests StoreTests SearchTests LensLayoutTests StripTests richTextRoundTrip imageAndFilesRoundTrip readsTextInImages)
for s in $suites; do $helper --test-bundle-path $bundle $bundle --testing-library swift-testing --filter $s > $logs/$s 2>&1 & done
wait
for s in $suites; do
  if grep -qE "Test run with [1-9][0-9]* tests?.* passed" $logs/$s; then grep "Test run with" $logs/$s | sed "s/^/$s: /"
  else failed=1; echo "$s FAILED"; cat $logs/$s; fi
done
rm -rf $logs; exit $failed
