# Sourced by the other scripts. With full Xcode nothing here is needed. With only the
# Command Line Tools, the newest SDK turns @State into a macro whose plugin ships with Xcode,
# so build against the 26 SDK, and point the compiler at the Testing macros.
TEST_FLAGS=()
if [[ "$(xcode-select -p)" == *CommandLineTools* ]]; then
  CLT="$(xcode-select -p)"
  for sdk in "$CLT"/SDKs/MacOSX26*.sdk; do [[ -d "$sdk" ]] && export SDKROOT="$sdk"; done
  TEST_FLAGS=(-Xswiftc -plugin-path -Xswiftc "$CLT/usr/lib/swift/host/plugins/testing")
fi
