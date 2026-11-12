// Rebuild Phase A assets from one Ledger K vector. Requires Node.js and sharp.
const fs = require('node:fs');
const path = require('node:path');
const sharp = require('sharp');
const root = path.resolve(__dirname, '..');
const primary = '#5A4BDA', deep = '#3F34A8';
const kPath = 'M39 34V94M43 66L88 29M43 66L89 99';
const k = color => `<path d="${kPath}" fill="none" stroke="${color}" stroke-width="12" stroke-linecap="round" stroke-linejoin="round"/>`;
const badge = inverse => `<rect width="128" height="128" rx="28" fill="${inverse ? 'white' : primary}"/>${k(inverse ? primary : 'white')}`;
const svg = content => `<svg xmlns="http://www.w3.org/2000/svg" width="512" height="512" viewBox="0 0 128 128">${content}</svg>`;
function write(relative, bytes) {
  const p = path.join(root, relative);
  fs.mkdirSync(path.dirname(p), {recursive: true});
  fs.writeFileSync(p, bytes);
}
async function main() {
  const icon = svg(badge(false));
  write('assets/branding/ledger-mark.svg', icon);
  write('assets/branding/app-icon.svg', icon);
  write('assets/branding/splash-mark.svg', svg(badge(true)));
  write('assets/branding/ledger-mark.png', await sharp(Buffer.from(icon)).png().toBuffer());
  write('assets/branding/app-icon.png', await sharp(Buffer.from(icon)).png().toBuffer());
  write('assets/branding/splash-mark.png', await sharp(Buffer.from(svg(badge(true)))).png().toBuffer());
  // Native lockup fits inside the Android 12 splash safe circle, including name.
  const lockup = `<svg xmlns="http://www.w3.org/2000/svg" width="288" height="288" viewBox="0 0 288 288"><g transform="translate(108 88) scale(.5625)">${badge(true)}</g><text x="144" y="192" text-anchor="middle" fill="white" font-family="Arial,sans-serif" font-size="24" font-weight="600">Smart Khata</text></svg>`;
  for (const [density, size, scale] of [['mdpi',48,1],['hdpi',72,1.5],['xhdpi',96,2],['xxhdpi',144,3],['xxxhdpi',192,4]]) {
    write(`android/app/src/main/res/mipmap-${density}/ic_launcher.png`, await sharp(Buffer.from(icon)).resize(size,size).png().toBuffer());
    write(`android/app/src/main/res/drawable-${density}/splash_lockup.png`, await sharp(Buffer.from(lockup)).resize(Math.round(288*scale)).png().toBuffer());
  }
  const vector = (size, scale, shift, body) => `<?xml version="1.0" encoding="utf-8"?><vector xmlns:android="http://schemas.android.com/apk/res/android" android:width="${size}dp" android:height="${size}dp" android:viewportWidth="128" android:viewportHeight="128"><group android:scaleX="${scale}" android:scaleY="${scale}" android:translateX="${shift}" android:translateY="${shift}">${body}</group></vector>\n`;
  const nativeK = `<path android:pathData="${kPath}" android:fillColor="@android:color/transparent" android:strokeColor="#FFFFFFFF" android:strokeWidth="12" android:strokeLineCap="round" android:strokeLineJoin="round"/>`;
  write('android/app/src/main/res/drawable/ic_launcher_foreground.xml', vector(108,.70,19.2,nativeK));
  write('android/app/src/main/res/drawable/brand_mark.xml', vector(72,1,0,nativeK));
  write('android/app/src/main/res/drawable/splash_icon.xml', vector(288,.60,25.6,nativeK));
  write('android/app/src/main/res/drawable/ic_launcher_background.xml', `<?xml version="1.0" encoding="utf-8"?><shape xmlns:android="http://schemas.android.com/apk/res/android"><solid android:color="${primary}"/></shape>\n`);
  write('android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml','<?xml version="1.0" encoding="utf-8"?><adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android"><background android:drawable="@drawable/ic_launcher_background"/><foreground android:drawable="@drawable/ic_launcher_foreground"/><monochrome android:drawable="@drawable/ic_launcher_foreground"/></adaptive-icon>\n');
  for (const variant of ['drawable','drawable-v21']) {
    write(`android/app/src/main/res/${variant}/launch_background.xml`, `<?xml version="1.0" encoding="utf-8"?><layer-list xmlns:android="http://schemas.android.com/apk/res/android"><item><shape><solid android:color="${deep}"/></shape></item><item android:gravity="center" android:drawable="@drawable/splash_lockup"/></layer-list>\n`);
  }
  for (const variant of ['values','values-night','values-v31','values-night-v31']) {
    const modern = variant.includes('v31');
    write(`android/app/src/main/res/${variant}/styles.xml`, `<?xml version="1.0" encoding="utf-8"?>\n<resources><style name="LaunchTheme" parent="@android:style/Theme.Light.NoTitleBar"><item name="android:windowBackground">@drawable/launch_background</item><item name="android:windowLightStatusBar">false</item><item name="android:statusBarColor">${deep}</item><item name="android:navigationBarColor">${deep}</item>${modern ? `<item name="android:windowSplashScreenBackground">${deep}</item><item name="android:windowSplashScreenAnimatedIcon">@drawable/splash_lockup</item>` : ''}</style>${modern ? '' : '<style name="NormalTheme" parent="@android:style/Theme.Light.NoTitleBar"><item name="android:windowBackground">?android:colorBackground</item></style>'}</resources>\n`);
  }
}
main().catch(error => {console.error(error); process.exitCode=1;});
