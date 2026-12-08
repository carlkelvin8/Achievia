# Legal changes for review (draft, 3 November 2026)

Draft wording only. Nothing here has been published, and it is not legal advice.
Have the person responsible for ACHIEVIA's legal documents approve it. The PDFs
in `assets/legal/` are not changed yet, and their source files are not in this
repository: the edited PDFs have to be exported from wherever they were written,
then replaced so the next app build carries them.

## Why

| Decision | Conflict today |
|---|---|
| Android payments use PayMongo | Both PDFs say Android purchases use Google Play Billing |
| The app is for 18 and over | Both PDFs and the website allow minors |
| Accounts can be deleted in the app | Both PDFs describe archiving and email requests |
| Students can chat with each other | No PDF section covers chat, reports or blocks |

The website's `/privacy` page is a different document from the PDF in the app. It
already names PayMongo, but it uses `support@achievia.app`, which is marked in
`website/src/lib/site.ts` as a placeholder, while the PDFs use
`achieviaph@gmail.com`. Pick one policy and one address, and use the same in the
app, on the website and in Play Console.

## Privacy Policy PDF

**Section 4, second paragraph: replace with**

> Subscriptions and Mother Notes purchases start inside the ACHIEVIA App. iOS
> purchases are handled through Apple In-App Purchase. Android purchases are paid
> on a secure checkout page operated by PayMongo, which opens outside the App. We
> receive transaction-related data such as an order reference, purchased product,
> payment method type, payment confirmation, refund status and purchase dates as
> needed to deliver service. Card and e-wallet credentials are entered with
> PayMongo and are not received or stored by ACHIEVIA.

**Section 12: in the second paragraph, replace the first sentence with**

> Apple and PayMongo act as separate parties responsible for their own payment
> processing and fraud checks.

**Section 15, item (1): replace with**

> (1) account sign-in providers and payment providers, including Apple, Google and
> PayMongo;

**Section 3: add at the end**

> If you use chat, we store the messages you send and receive so that they can be
> delivered. If you report a chat or message, or block someone, we keep that record,
> and a report includes a copy of the reported message.

**Sections 18 and 19: add at the start of section 18**

> You can permanently delete your account in the App under Settings, Delete account,
> or by following the instructions at [website]/delete-account. Deletion removes your
> profile, study records, entitlements and direct chats. We keep payment records and
> chat reports without your account, for the legal, accounting and safety purposes
> described in this Policy. Accounts you do not delete may be archived as described
> below.

**Section 19, second paragraph: remove.** The new paragraph above replaces it.

**Section 22: replace with**

> ACHIEVIA is intended only for users who are 18 years of age or older. We do not
> knowingly collect personal data from anyone under 18. If you believe a person under
> 18 has registered, contact achieviaph@gmail.com and we will remove the account.

**Section 10: remove the last clause of the second paragraph** ("particularly those
involving minors").

**Section 2: registration fields.** Already matches the app after this change. The
sign-up field now asks for barangay, city or municipality, and province. Existing
accounts keep the address they entered.

## Terms of Service PDF

The section numbers below need checking against the PDF.

**Eligibility (the passage on minors and guardians): replace with**

> You must be at least 18 years old to create an account or use ACHIEVIA.

**Payments (the passage naming Google Play Billing): replace with**

> Payments inside the Android App are processed through PayMongo on a checkout page
> outside the App. Payments inside the iOS App are processed through Apple In-App
> Purchase.

**Refunds (the passage naming Google Play Billing): replace with**

> For purchases processed through Apple In-App Purchase, refund eligibility may be
> administered through Apple. For purchases processed through PayMongo, request a
> refund from achieviaph@gmail.com.

**Third-party services (the passage naming Google Play Billing): replace it with
PayMongo.**

**New section: Chat and community rules**

> Chat is for study and respectful discussion. You must not send content that harasses,
> threatens or bullies others, hate speech, sexual content, spam, scams, or content that
> breaks the law or shares exam materials or another person's private information
> without permission.
>
> You can report a chat or message and block another user in the App. ACHIEVIA reviews
> reports and may remove content, or restrict or terminate accounts, that break these
> rules. Report urgent concerns to achieviaph@gmail.com.

**Account closure: add**

> You may permanently delete your account at any time in the App. Deleting an account
> ends any paid access and does not by itself entitle you to a refund.

## Decisions still needed

1. **Who reviews chat reports, and how quickly?** The Terms above promise a review.
2. **Existing users under 18.** The new check applies only to new sign-ups. Decide
   what happens to accounts that already exist. To count them:

   ```sql
   select count(*) from public.profiles where age < 18;
   ```

3. **PayMongo.** The payment change in these documents records what the app does. It
   does not resolve the Google Play payments policy risk.
