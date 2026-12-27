# AMS for iPhone

The iPhone version of AMS: Attendance Management System, for iOS 16.4 or newer.

**It is written, but it has not been built or run yet.** Apple's build program, Xcode, runs only on a Mac. The steps below
use a free online Mac from GitHub for the first build.

## Step 1: Build and test it on an online Mac

1. Open https://github.com/drmohsin/AMS and sign in.
2. Choose **Add file** > **Upload files**.
3. From the `AttendanceApp` folder on your PC, drag the `iphone` folder onto the page. Wait for all 38 files, then click
   **Commit changes**.
4. Add the build file. It must be typed in, because GitHub's upload page skips folders that start with a dot:
   - On the main page choose **Add file** > **Create new file**.
   - In the name box type `.github/workflows/iphone.yml`
   - Open `AttendanceApp\.github\workflows\iphone.yml` on your PC with Notepad, copy everything and paste it into the big box.
   - Click **Commit changes**.
5. Open the **Actions** tab. The build "iPhone app" starts by itself.
6. When it has finished, open it and download **iphone-results** at the bottom of the page. It has pictures of every screen
   and sample PDF, Word and Excel reports, all with made-up students.
A red cross means that something needs a correction, which is normal for a first build. `log.txt` in the download tells what.

The page is public, so anyone can see this code. It has no student data and no passwords.

## Step 2: Join the Apple Developer Program

This is only for you to do, because Apple checks your identity and asks for payment.

1. Go to https://developer.apple.com/programs/enroll/ and sign in with your Apple Account. It must have two-factor authentication.
2. Choose **Individual** (your legal name is shown as the seller) or **Organization** (for a university; it needs a D-U-N-S number).
3. Pay the yearly fee: 99 US dollars, or the price in your region. Accredited educational institutions can ask Apple for a fee waiver.

## Step 3: Test on a real iPhone, then publish

After step 2, the app has to be signed with your Apple account and sent to App Store Connect. That part is not set up yet,
because it needs your account. Teachers can then try it with Apple's TestFlight app before you publish.

Apple reviews the app before it appears in the App Store. You will need:

- **Name:** at most 30 characters, so the full title does not fit. Suggestion: `AMS Attendance Manager`
- **Subtitle:** `Class attendance and marks`
- **Category:** Education
- **Privacy policy:** put `privacy-policy.html` from this folder on a public web page
- **Privacy answers:** the app collects no data
- **Support link:** a web page with a way to contact you
- **Pictures:** from **iphone-results**, or new ones from an iPhone

From April 2027 Apple accepts only apps built with the iOS 27 tools. If you upload after that, the build file needs a newer Mac.

## Different from the Android app

- **Files** are in the iPhone's **Files** app under **On My iPhone** > **Attendance Management System**.
- **Deleting the app also deletes its Excel files and reports.** On Android they stay. Copy them to a computer regularly.
- **Send Report** uses the iPhone's Mail app. If Mail is not set up, choose another app and type the address yourself.
- **University logo:** choose it from the photo gallery. The NED logo is not built in.
- **CSV export** is left out. The Excel file has the same information.
- **Courses do not move** between Android and iPhone. Class lists in Excel work in both.

## For a developer

Open `AMS.xcodeproj` in Xcode 26, choose your team under Signing and press Run. There are no other libraries.

- `AMS/Core`: students, marks, class lists, Excel and Word files
- `AMS/Reports`: PDF pages
- `AMS/Views`: screens
- `AMSTests` and `AMSUITests`: tests; the app argument `-demo` starts a debug build with made-up students
