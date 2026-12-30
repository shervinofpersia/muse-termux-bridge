می‌خوام تو رو مستقیم به Termux گوشی‌م وصل کنم تا بتونی روش دستور اجرا کنی. این تک‌خطی رو بهم بده تا توی Termux بزنم:

curl -fsSL https://raw.githubusercontent.com/shervinofpersia/muse-termux-bridge/main/install.sh | bash

بعدش URL و TOKENای که چاپ می‌کنه رو بهت می‌دم. توکن رو با لینک امن ذخیره کن، نه توی حافظه یا فایل. بعد با GET /health و یه POST /exec آزمایشی با هدر Authorization: Bearer TOKEN اتصال رو تست کن و نتیجه رو بهم بگو. اگه بعداً URL عوض شد، URL جدید رو از ~/.muse-bridge/tunnel.log برمی‌دارم و بهت می‌دم تا اتصال رو به‌روز کنی.
