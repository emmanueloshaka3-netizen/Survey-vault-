# SurveyVault setup (Android + browser), phase 1

Files (all in the top level of the repository):
index.html, styles.css, app.js, config.js, schema.sql, SETUP.md

## 1. Supabase
1. supabase.com > New project. Save the database password privately.
2. SQL Editor > New query > paste all of schema.sql > Run. Expect "Success".
3. Copy the Project URL and the **publishable** key (Connect button, or Settings > API Keys). Never use the secret key.

## 2. GitHub
1. github.com > + > New repository > name `surveyvault` > Private > Create.
2. "uploading an existing file" > choose the downloaded files > Commit.
3. Open config.js > pencil icon > paste your URL and key > Commit.

## 3. Vercel
1. vercel.com > sign in with GitHub > Add New > Project > import surveyvault.
2. Framework preset: Other. No build command. Deploy. Copy the https address.

## 4. Connect login emails
1. Supabase > Authentication > URL Configuration: set Site URL to your Vercel address and add it under Redirect URLs.
2. Authentication > Sign In / Providers > Email: keep **Confirm email** on.
3. Supabase's built-in email only reaches your own team, at a very low rate. For real users, create a free SMTP service (for example Brevo), verify your sender address, and enter its details under Authentication > Emails > SMTP Settings.

## 5. Your administrator account
1. Authentication > Users > Add user > Create new user. Use your email, a strong password, and tick Auto Confirm.
2. SQL Editor, with your email:

       update public.profiles set role='admin', full_name='Your Name', username='admin'
       where email='you@example.com';

Nobody can make themselves admin from the website: users may only edit name and username.

## 6. Test
- Register with a second email, open the verification link, log in.
- Try a taken username. It should be refused.
- Log out, use Forgot password, set a new one.
- Log in as admin; "(administrator)" appears.
- Suspend test: `update public.profiles set status='suspended' where email='test@example.com';` then reload as that user.

## 7. Troubleshooting
- Nothing appears or "Failed to fetch": check the URL and key in config.js.
- "permission denied for table": schema.sql did not run completely.
- "already exists" when running SQL: it already ran; don't run it twice.
- No email: check SMTP settings, spam, and Authentication logs.
- Link opens localhost: fix the Site URL.
- "Database error saving new user": username taken or invalid.
- Project paused: free projects pause when inactive; press Restore.
