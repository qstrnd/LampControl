# Connect your lamps

Every lamp has a secret key. Smart Life knows it but doesn't show it, so you look it up once on the website of
Tuya, the company behind Smart Life. You don't need to install or program anything.

**You need:** a computer, your phone, and lamps that already work in the Smart Life app.

1. **Create a free account.** On the computer, open [platform.tuya.com](https://platform.tuya.com) and sign up.
   If it asks for an account type, skip that.
2. **Create a project.** Click **Cloud**, then **Create Cloud Project**. Any name is fine. Choose **Smart Home**
   twice, and the data center for your region (Central Europe for most of Europe). On the next page, click
   **Authorize**.
3. **Link Smart Life.** In the project, open **Devices**, then **Link App Account**, then **Add App Account**.
   A QR code appears. In Smart Life on your phone, tap **Me**, then the scan button at the top, and scan it.
   If you're asked, choose **Automatic** and **Read Only**.
4. **Copy the device ID.** Your lamps are now in the list on the website. Copy the **Device ID** of one lamp.
5. **Find the key.** Click **Cloud**, then **API Explorer**, then **Device Management**, then
   **Query Device Details**. Paste the device ID and click **Submit Request**. In the answer, find
   **local_key**: the 16 characters between the quotation marks are the key.
6. **Add the lamp.** In Lamp Control, tap **+**, then **Add One Lamp by Hand**. Enter a name, the key and the
   device ID. Leave the IP address empty: the app finds the lamp by itself.

Repeat steps 4 to 6 for every lamp.

**Keep the keys to yourself.** Anyone in your Wi-Fi who has a key can control that lamp.

## If something doesn't work

- **The list of lamps is empty:** the project is in the wrong data center. Create another one with a different
  data center and link Smart Life again.
- **The website reports an error or an expired service:** open the project's **Service API** tab and check that
  **IoT Core** is there. It is a free trial that you may have to extend. The app keeps working without it.
- **The app doesn't find the lamp:** the phone and the lamp must be in the same Wi-Fi, and the app needs
  permission for the local network (iPhone **Settings › Apps › Lamp Control**).
- **It worked before and stopped:** pairing a lamp again in Smart Life gives it a new key. Repeat steps 4 to 6.

Tuya changes its website from time to time, so a button may have a slightly different name.

Many lamps, or stuck? [An AI assistant can guide you](connect-with-ai.md).
