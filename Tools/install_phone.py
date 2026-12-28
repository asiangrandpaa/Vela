"""Build and install only for a specific paired iPhone. No device identifiers are saved."""
import datetime
import json
import plistlib
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
APP = ROOT / "Build/Device/Build/Products/Release-iphoneos/Vela.app"
BUNDLE = "app.velacursor.iphone"


def device_info(*args):
    result = subprocess.run(
        ["xcrun", "devicectl", *args, "--json-output", "-", "--quiet", "--timeout", "30"],
        cwd=ROOT, check=True, stdout=subprocess.PIPE,
    )
    return json.loads(result.stdout)["result"]


def choose(devices):
    phones = [d for d in devices if d["hardwareProperties"].get("deviceType") == "iPhone"
              and (d["hardwareProperties"].get("reality") == "physical" or
                   (not d["hardwareProperties"].get("reality")
                    and d["connectionProperties"].get("transportType") in {"localNetwork", "wired", "usb"}
                    and d["hardwareProperties"].get("platform") == "iOS"))]
    paired = [d for d in phones if d["connectionProperties"].get("pairingState") == "paired"]
    if not paired:
        raise ValueError("No paired physical iPhone. In Device Hub choose + → Pair Nearby Device. "
                         "On iOS 27+, open Settings → Privacy & Security → Developer Mode on the same Wi-Fi. "
                         "On older iOS versions, use a cable for initial pairing.")
    ready = [d for d in paired if d["deviceProperties"].get("ddiServicesAvailable")
             or d["connectionProperties"].get("tunnelState") == "connected"]
    if len(ready) > 1 or (not ready and len(paired) > 1):
        raise ValueError("More than one iPhone is paired. Select your phone in the Vela iPhone scheme in Xcode.")
    phone = (ready or paired)[0]
    if phone["deviceProperties"].get("developerModeStatus") == "disabled":
        raise ValueError("Enable Developer Mode on your iPhone, restart it and confirm the prompt on the phone.")
    return phone


def validate(profile, bundle, udid, now):
    if profile["ExpirationDate"] <= now:
        raise ValueError("The profile expired. Sign into Xcode and refresh the development profile.")
    if udid.upper() not in {i.upper() for i in profile.get("ProvisionedDevices", [])}:
        raise ValueError("The profile does not cover this iPhone. Check the selected team in Xcode.")
    team = profile["TeamIdentifier"][0]
    if bundle != BUNDLE or profile["Entitlements"].get("application-identifier") != team + "." + BUNDLE:
        raise ValueError("The app and development profile do not identify Vela.")
    return profile["ExpirationDate"]


def profile_for(app):
    return plistlib.loads(subprocess.check_output(
        ["security", "cms", "-D", "-i", str(app / "embedded.mobileprovision")]))


def main():
    phone = choose(device_info("list", "devices")["devices"])
    udid = phone["hardwareProperties"]["udid"]
    device = phone["identifier"]
    print("Preparing Vela for the paired iPhone. Keep it unlocked.", flush=True)
    subprocess.run([
        "xcodebuild", "-quiet", "-project", "Vela.xcodeproj", "-scheme", "Vela iPhone",
        "-configuration", "Release", "-derivedDataPath", "Build/Device",
        "-destination", "platform=iOS,id=" + udid, "-destination-timeout", "90",
        "-allowProvisioningUpdates", "-allowProvisioningDeviceRegistration", "build",
    ], cwd=ROOT, check=True)
    subprocess.run(["codesign", "--verify", "--strict", str(APP)], check=True)
    info = plistlib.loads((APP / "Info.plist").read_bytes())
    expiry = validate(profile_for(APP), info["CFBundleIdentifier"], udid,
                      datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None))
    print("Signature and iPhone registration verified. Installing…", flush=True)
    subprocess.run(["xcrun","devicectl","device","install","app","--device",device,
                    "--timeout","120",str(APP)], check=True)
    apps = device_info("device","info","apps","--device",device,"--bundle-id",BUNDLE)["apps"]
    if not any(a.get("bundleIdentifier") == BUNDLE and str(a.get("bundleVersion")) == info["CFBundleVersion"]
               for a in apps):
        raise ValueError("iOS did not confirm this build. Check Device Hub’s device report.")
    print("Vela is installed. This development profile expires on", expiry.date())


if __name__ == "__main__":
    try:
        main()
    except ValueError as exc:
        sys.exit(str(exc))
    except subprocess.CalledProcessError:
        sys.exit("Apple’s tools reported an error. Check the message above and keep your iPhone unlocked.")
