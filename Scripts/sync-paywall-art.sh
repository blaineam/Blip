#!/bin/sh
# Prepares what the plans screen needs and this public repository does not hold. xcodegen runs it
# before generating the project (project.yml, preGenCommand).
#
#  - Paywall/Private/ (git-ignored): the bundle pictures' code and icons, the plan cards' pictures, and the
#    Miller Suite app list.
#  - BlipMobileUITests/Generated/Suite.storekit (git-ignored): the StoreKit test configuration.
#
# The hand-off, first found wins:
#   $PAYWALL_HANDOFF       a directory holding for-each-app/Shared and for-each-app/Blip
#   $PAYWALL_HANDOFF_GIT   a clone URL of the private hand-off (a secret environment variable in Xcode Cloud)
#   a "Licensing" checkout beside the main checkout or any folder above it (branch $PAYWALL_HANDOFF_BRANCH)
# The app list, first found wins:
#   $MILLER_SUITE_REGISTRY_B64   base64 of the file (the Xcode Cloud secret environment variable)
#   $MILLER_SUITE_REGISTRY       path to the file
#   _private/miller-suite-registry.json beside the main checkout or any folder above it
#
# Without a source it keeps what is there, or writes plain stand-ins so the app still builds: the
# plan pictures then show no icons and only plans bought in Blip are recognised. Pass --require to
# fail instead (release archives).
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEST="$ROOT/Paywall/Private"
BRANCH="${PAYWALL_HANDOFF_BRANCH:-paywall-handoff}"
REQUIRE="${1:-}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# --- StoreKit test configuration. The display "prices" are just a counter. ---
mkdir -p "$ROOT/BlipMobileUITests/Generated"
python3 -I - "$ROOT/BlipMobileUITests/Generated/Suite.storekit" <<'PY'
import json, sys
app = "com.blainemiller.Blip"
def item(n, product, name, **extra):
    return dict(displayPrice=str(n), familyShareable=False, internalID=str(100 + n), productID=product, referenceName=name,
                localizations=[dict(description=name + " (test)", displayName=name, locale="en_US")], **extra)
def sub(n, tier, period, group_number, name):
    return item(n, f"{app}.suite.{tier}.{period}", name, adHocOffers=[], codeOffers=[], winbackOffers=[], groupNumber=group_number,
                recurringSubscriptionPeriod="P1M" if period == "monthly" else "P1Y", subscriptionGroupID="21000001",
                type="RecurringSubscription")
config = dict(identifier="5A3B1E00", nonRenewingSubscriptions=[], settings={}, version=dict(major=4, minor=0),
    products=[item(1, app + ".pro", "Blip Pro", type="NonConsumable"),
              item(2, app + ".suite.ultimate.lifetime", "Ultimate Lifetime", type="NonConsumable")],
    subscriptionGroups=[dict(id="21000001", localizations=[], name="Miller Suite", subscriptions=[
        sub(3, "ultimate", "monthly", 1, "Ultimate Monthly"), sub(4, "ultimate", "yearly", 1, "Ultimate Yearly"),
        sub(5, "suite", "monthly", 2, "Miller Suite Monthly"), sub(6, "suite", "yearly", 2, "Miller Suite Yearly")])])
open(sys.argv[1], "w").write(json.dumps(config, indent=2) + "\n")
PY

# A linked worktree can live anywhere, so search upwards from the main checkout.
TOP="$(cd "$ROOT" && cd "$(git rev-parse --git-common-dir 2>/dev/null || echo .)" && pwd)"

SHARED=""
if [ -n "${PAYWALL_HANDOFF:-}" ]; then
  SHARED="$PAYWALL_HANDOFF/for-each-app/Shared"
elif [ -n "${PAYWALL_HANDOFF_GIT:-}" ]; then
  if git clone -q --depth 1 --branch "$BRANCH" "$PAYWALL_HANDOFF_GIT" "$TMP/handoff" 2>/dev/null; then
    SHARED="$TMP/handoff/for-each-app/Shared"
  else
    echo "warning: could not clone the paywall hand-off" >&2
  fi
else
  dir="$TOP"
  while [ "$dir" != "/" ]; do
    for ref in "origin/$BRANCH" "$BRANCH"; do
      if git -C "$dir/Licensing" rev-parse -q --verify "$ref^{commit}" >/dev/null 2>&1; then
        git -C "$dir/Licensing" archive "$ref" for-each-app/Shared for-each-app/Blip | tar -x -C "$TMP"
        SHARED="$TMP/for-each-app/Shared"
        break 2
      fi
    done
    dir="$(dirname "$dir")"
  done
fi

mkdir -p "$DEST"

# --- The Miller Suite app list. ---
REGISTRY="$DEST/miller-suite-registry.json"
SRC="${MILLER_SUITE_REGISTRY:-}"
if [ -z "${MILLER_SUITE_REGISTRY_B64:-}" ] && [ -z "$SRC" ]; then
  dir="$TOP"
  while [ "$dir" != "/" ]; do
    if [ -f "$dir/_private/miller-suite-registry.json" ]; then SRC="$dir/_private/miller-suite-registry.json"; break; fi
    dir="$(dirname "$dir")"
  done
fi
if [ -n "${MILLER_SUITE_REGISTRY_B64:-}" ]; then
  printf '%s' "$MILLER_SUITE_REGISTRY_B64" | base64 --decode > "$REGISTRY"
elif [ -n "$SRC" ] && [ -f "$SRC" ]; then
  cp "$SRC" "$REGISTRY"
fi
if [ -f "$REGISTRY" ]; then
  plutil -convert json -o /dev/null "$REGISTRY" || { echo "error: the Miller Suite app list is not valid JSON" >&2; exit 1; }
else
  [ "$REQUIRE" = "--require" ] && { echo "error: the Miller Suite app list was not found" >&2; exit 1; }
  echo "warning: no Miller Suite app list; plans bought in other apps will not be recognised" >&2
  printf '{"games":[],"utilities":[]}\n' > "$REGISTRY"
fi

# --- The card and bundle pictures. ---
CARDS="${SHARED%/Shared}/Blip/Blip paywall.xcassets"
if [ -n "$SHARED" ] && [ -f "$SHARED/PaywallArt.swift" ] && [ -d "$SHARED/Bundle icons.xcassets" ] && [ -d "$CARDS" ]; then
  rm -rf "$DEST/Bundle icons.xcassets" "$DEST/Blip paywall.xcassets" "$DEST/PaywallArt.swift"
  # The direct Mac download compiles this folder too and has no plans screen.
  { echo "#if APPSTORE || os(iOS)"; cat "$SHARED/PaywallArt.swift"; echo "#endif"; } > "$DEST/PaywallArt.swift"
  cp -R "$SHARED/Bundle icons.xcassets" "$DEST/Bundle icons.xcassets"
  cp -R "$CARDS" "$DEST/Blip paywall.xcassets"
  find "$DEST" -name .DS_Store -delete
  echo "Paywall art copied"
  exit 0
fi

if [ "$REQUIRE" = "--require" ]; then
  echo "error: the private paywall hand-off was not found" >&2
  exit 1
fi
if [ -f "$DEST/PaywallArt.swift" ] && grep -q "struct PaywallPicture" "$DEST/PaywallArt.swift"; then
  echo "Paywall art: keeping the existing files"
  exit 0
fi
echo "warning: no paywall hand-off; the plan cards show the drawn art and the bundle pictures no icons" >&2
cat > "$DEST/PaywallArt.swift" <<'STUB'
// Stand-in written by Scripts/sync-paywall-art.sh when the private hand-off is not available.
#if APPSTORE || os(iOS)
import SwiftUI
import MillerSuite

/// A card's picture. Only shown when the asset is there, which it is not without the hand-off.
struct PaywallPicture: View {
    let narrow: String, wide: String
    var from: CGFloat = 520
    var body: some View { Image(narrow).resizable().scaledToFill() }
}

/// A bundle's picture without icons.
@MainActor enum PaywallBundles {
    static func wall(_ tier: SuiteTier, own: String, colors: [Color]) -> SuiteIconWall {
        SuiteIconWall(own: nil, others: [], colors: colors)
    }
}
#endif
STUB
