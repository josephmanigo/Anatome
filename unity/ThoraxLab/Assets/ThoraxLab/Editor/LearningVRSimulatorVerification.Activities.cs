using System;
using System.Collections.Generic;
using System.Linq;
using TMPro;
using ThoraxLab.Learning;
using UnityEngine.UI;

namespace ThoraxLab.Editor
{
    public sealed partial class LearningVRSimulatorVerificationRunner
    {
        IEnumerable<int> VerifyMyActivities()
        {
            app.EnterPreview();
            app.Progress.orientationCompleted = true;
            var variant = app.Catalog.units.Single(u => u.id == "airways").variants
                .Single(v => v.mode == LearningMode.IdentifyEnumerate && v.difficulty == Difficulty.Easy);
            void Click(string label)
            {
                var button = app.UI.Root.GetComponentsInChildren<Button>().Single(b => b.name == label);
                Require("button/" + label, button.interactable, label + " can be selected on the game panel.");
                button.onClick.Invoke();
            }
            bool HasText(string value) => app.UI.Root.GetComponentsInChildren<TMP_Text>().Any(t => t.text.Contains(value));
            void Complete()
            {
                foreach (var o in variant.objectives)
                    app.Emit(new InteractionAction { targetId = o.targetId, kind = o.action, contactVerified = true });
                app.Finish();
            }
            app.StartActivity(variant, SessionPhase.Assessment); yield return 4;
            app.Emit(new InteractionAction { targetId = variant.objectives[1].targetId, kind = ActionKind.Select, contactVerified = true });
            Complete(); yield return 2;
            var source = app.Progress.attempts.Single();
            source.completedUtc = DateTime.UtcNow.AddDays(-8).ToString("o");
            float original = source.score;
            var rewards = app.Progress.rewards.Count;
            app.UI.ShowHub(); Click("My Activities"); yield return 2;
            Require("history/list", HasText("Reviews due (1)") && HasText("95%"), "Original result and the week review appear.");
            Click("Airways · Identify & Enumerate · Easy"); Click("Review my answers");
            Require("history/evidence", HasText("Incorrect") && HasText("Correct") && HasText("bronchus") && HasText("trachea"), "The original action history shows the wrong structure and the right one.");
            app.UI.ShowActivityDetails(source.id); Click("Try again"); yield return 3;
            Require("history/real_replay", app.CanInteract && app.ActiveReplay != null && app.Engine.Attempt.id != source.id, "Try again opens a separate interactive activity.");
            Complete(); yield return 2;
            Require("history/replay_isolated", app.Progress.attempts.Count == 1 && source.score == original &&
                app.Progress.rewards.Count == rewards && HasText("Replay 100%"), "A perfect replay leaves the original score and career record intact.");
            Click("7-day review · Ready"); yield return 2;
            var week = app.Progress.reviews.Single(r => r.kind == ReviewKind.Week);
            for (int i = 0; i < week.items.Count; i++)
            {
                var q = week.items[i]; Click(i == 0 ? q.options.First(x => x != q.correct) : q.correct);
                Require("history/week_feedback/" + i, app.UI.ScreenName == "Review feedback", "Week review shows corrective feedback.");
                Click(i + 1 == week.items.Count ? "See result" : "Next question");
            }
            Require("history/week_result", week.CorrectCount == week.items.Count - 1 && HasText("first submission"), "Weekly score is separate.");
            source.completedUtc = DateTime.UtcNow.AddDays(-31).ToString("o");
            app.UI.ShowActivityDetails(source.id); Click("30-day retention check · Ready"); yield return 2;
            var month = app.Progress.reviews.Single(r => r.kind == ReviewKind.Month);
            for (int i = 0; i < month.items.Count; i++)
            {
                Require("history/unaided/" + i, !HasText("Correct answer:") && app.UI.ScreenName == "Recall question", "No answers or hints appear before completion.");
                var q = month.items[i]; Click(i == 0 ? q.options.First(x => x != q.correct) : q.correct);
                if (i == 0) { app.UI.ShowMyActivities(); app.UI.ShowActivityDetails(source.id); Click("30-day retention check · Continue"); }
            }
            Require("history/retention_result", app.UI.ScreenName == "Recall results" && HasText("Correct answer:") &&
                source.score == original && month.CorrectCount == month.items.Count - 1, "First responses survive leaving and reopening the check.");
            var disk = UnityEngine.JsonUtility.FromJson<ProgressSnapshot>(UnityEngine.JsonUtility.ToJson(app.Progress));
            Require("history/unity_save", disk.reviews.Count == 3 && disk.attempts.Single().score == original &&
                disk.reviews.Single(r => r.kind == ReviewKind.Month).items[0].selected == month.items[0].selected &&
                disk.reviews.Single(r => r.kind == ReviewKind.Replay).replay.score == 100,
                "The on-device Unity serializer round-trips original, replay, week and month records.");
            app.EnterPreview(); app.UI.ShowMyActivities();
            Require("history/account_switch", HasText("Finish a lesson") && !HasText("95%"), "A new guest session sees only its own activities.");
        }
    }
}
