import type { Metadata } from "next";
import { SITE } from "@/lib/site";

export const metadata: Metadata = {
  title: "Delete your account",
  description: "How to delete your Achievia account and what happens to your data.",
};

export default function DeleteAccount() {
  const email = SITE.privacyEmail;
  const subject = encodeURIComponent("Delete my Achievia account");
  return (
    <div className="section">
      <article className="container narrow legal">
        <h1>Delete your Achievia account</h1>
        <p>
          You can delete your Achievia account and its data at any time, in the app or by email.
          Deletion is permanent and cannot be undone.
        </p>

        <h2>In the app</h2>
        <ol>
          <li>Open Achievia and sign in.</li>
          <li>Go to <strong>Settings</strong> and tap <strong>Delete account</strong>.</li>
          <li>Type <strong>DELETE</strong> and confirm.</li>
        </ol>

        <h2>By email</h2>
        <p>
          If you can no longer open the app, email{" "}
          <a href={`mailto:${email}?subject=${subject}`}>{email}</a> with the subject “Delete my
          Achievia account” from the address registered to your account. We may ask you to confirm
          that the account is yours.
        </p>

        <h2>What is deleted</h2>
        <ul>
          <li>Your profile: name, birthday, username, email, school, location and profile picture.</li>
          <li>Your study records: answers, scores, mock board results, progress, streaks and rankings.</li>
          <li>Your tasks, goals and reminders.</li>
          <li>Your direct chats, including the messages in them.</li>
          <li>Your subscription, Mother Notes access and free trial.</li>
        </ul>

        <h2>What is kept</h2>
        <ul>
          <li>
            <strong>Payment records:</strong> amount, plan, dates and payment reference, without your
            account, for as long as accounting and tax rules require.
          </li>
          <li>
            <strong>Chat reports:</strong> a report you made, or a report about you, including a copy
            of the reported message, without your account, to keep other students safe.
          </li>
        </ul>
        <p>Deleting your account does not automatically refund a purchase.</p>
      </article>
    </div>
  );
}
