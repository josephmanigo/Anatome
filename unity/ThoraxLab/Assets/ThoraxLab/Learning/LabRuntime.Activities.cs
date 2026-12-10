using System;
using System.Linq;
using UnityEngine;

namespace ThoraxLab.Learning
{
    public sealed partial class LabRuntime
    {
        public ActivityReview ActiveReplay { get; private set; }

        public ScenarioVariant HistoryVariant(AttemptRecord source) => source == null ? null :
            Catalog.units.SelectMany(u => u.variants).FirstOrDefault(v => v.id == source.scenarioId && v.version == source.contentVersion);

        public ActivityReview StartHistoryReview(AttemptRecord source, ReviewKind kind)
        {
            if (saveBlocked || Session.busy || (!XRReady && !VerificationRunning)) return null;
            var variant = HistoryVariant(source);
            var review = ActivityHistory.Start(Progress, source, variant, kind, DateTimeOffset.UtcNow,
                o => structures.TryGetValue(o.targetId, out var anatomy) ? anatomy.record.name : o.title);
            if (review == null) return null;
            if (kind == ReviewKind.Replay)
            {
                var saved = review.replay;
                var resumed = ProgressRules.CanResume(saved, variant) && saved.userId == Progress.userId &&
                    saved.resetGeneration == Progress.resetGeneration ? JsonUtility.FromJson<AttemptRecord>(JsonUtility.ToJson(saved)) : null;
                BeginActivity(variant, SessionPhase.Assessment, resumed, review);
                if (resumed != null && ActiveReplay == review)
                {
                    foreach (var objective in variant.objectives.Where(o => Engine.IsComplete(o.id)))
                        if (objective.action == ActionKind.Place && structures.TryGetValue(objective.targetId, out var s)) s.RestorePose();
                    Procedure.RestoreCheckpoint();
                }
            }
            else SaveReviewProgress();
            return review;
        }

        public bool AnswerRecall(ActivityReview review, int index, string choice)
        {
            if (saveBlocked || !ActivityHistory.Reviews(Progress).Contains(review) ||
                !ActivityHistory.Submit(review, index, choice, DateTimeOffset.UtcNow)) return false;
            SaveReviewProgress();
            return true;
        }

        void SaveReviewProgress()
        {
            if (Preview || progressStore == null || saveBlocked) return;
            try { progressStore.Save(Progress); }
            catch (Exception e) { saveBlocked = true; SyncStatus = "Review save needs attention"; Message(e.Message); }
        }
    }
}
