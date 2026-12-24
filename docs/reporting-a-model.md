# Reporting a model

Most models in Power Station Bar are marked "untested": the code comes from projects that support them, but nobody has compared the app with the real station yet. If you own one, you can settle it in about ten minutes.

## Keep private things private

Reports are public. Do not post:

- the **serial number**, not even a part of it. It is on the station's label, in the brand's app and sometimes in the Bluetooth name
- your **account ID**, email or password
- raw Bluetooth captures. They can contain both

## Check the station

1. Close the brand's app on your phone. A station accepts one Bluetooth connection at a time.
2. Open Power Station Bar and wait until it shows the charge.
3. Compare it with the station's own screen in as many of these situations as you can. Give the numbers a few seconds to settle.
   - Nothing connected
   - Charging from the wall
   - A lamp or a kettle on an AC outlet
   - A phone or a laptop on USB
   - Solar panel or car charger, if you have one
4. Write down both numbers each time. Small differences are normal, because the two do not update at the same moment. A value that is ten times off, has the wrong direction or never changes is worth reporting.

You don't need every situation. "I could only check the wall charger" is useful too.

## Send the report

1. In the app's menu, choose **Copy Diagnostics**.
2. Paste the text into a text editor and read it. If you see your serial number or account ID, remove it, and please tell us, because it should not be there.
   The text lists the model, the app and macOS versions, recent connection states and which values the station reports, without the values.
3. Open a [model report](https://github.com/Nopelus/power-station-bar/issues/new?template=model.yml) and fill in the form.

## What happens next

If the values match, the model is marked "verified" in a later version. If they don't, we may ask for one or two more comparisons.

If your station is not in the [list](../README.md#supported-stations) at all, read [what can be added](adding-a-station.md#what-can-be-added) first.
