# Whole Child, Together: Delegate App

Small, accessible web tools for the Worcestershire Parent Carer Forum's *Whole Child, Together* workshops, which bring parent carers and school staff together.

Live at **https://wpcforum.github.io/Training/** (published with GitHub Pages from `main`).

All pages use WPCF branding on cream backgrounds, with easier-read text and calm colour options that carry across every page.

## Tools

### Ask a question (`questions/`)

Delegates send anonymous questions from their own phones, and they appear live on the facilitator's screen.

- **Delegates** open `https://wpcforum.github.io/Training/?s=CODE`, or open the app and type the session code.
- **Facilitator** signs in at `https://wpcforum.github.io/Training/questions/facilitator.html` with the passphrase. From there you can:
  - create sessions (one per workshop, e.g. `TREETOPS-JAN`) and copy the link to share
  - start or stop taking questions
  - see questions arrive (it checks every 5 seconds)
  - mark questions answered, hide them, or show one full-screen on the projector
  - download the questions as a spreadsheet, then delete them

**Privacy:** questions are stored with no names, emails, IP addresses or device details. Delegates are asked not to name children or staff. Only someone with the passphrase can read questions. Questions stay in the database until the facilitator deletes them.

#### One-off set-up (about 10 minutes)

1. Create a free account at supabase.com, ideally signed up with a WPCF email address so the forum owns it. Create a new project and choose the **London (eu-west-2)** region.
2. In the project, open **SQL Editor**, paste in everything from `questions/setup.sql`, and click **Run**.
3. Open a new query, paste in `questions/set-passphrase.sql`, change the passphrase in quotes to your own, and click **Run**. Don't save that query afterwards.
4. Go to **Project Settings → API**. Copy the **Project URL** and the **anon / publishable** public key. Never use the `service_role` or secret key.
5. Put those two values into `assets/config.js`. Both are designed to be public; the database only allows what `setup.sql` permits.

To change the passphrase later, run `set-passphrase.sql` again with the new one.

Free Supabase projects pause after a week with no activity. Open the facilitator page a day or so before each workshop. If the project has paused, restore it from the Supabase dashboard.

### Where do you stand? (`position-slider/`)

An anonymous before-and-after position line, run on one shared device.

1. Choose **Start of session** and pass the device round. Each person moves the slider privately and taps **Add my position**.
2. The facilitator taps **Show the group**.
3. At the end, choose **End of session** and repeat. The chart shows both rounds and the shift between the averages.
4. **Download picture** and **Download data** to keep the evidence, then **Clear all positions** under Facilitator settings.

Positions stay on that device only. Start and end answers aren't linked to individuals.
