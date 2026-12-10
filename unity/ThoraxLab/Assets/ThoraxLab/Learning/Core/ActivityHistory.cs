using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;

namespace ThoraxLab.Learning
{
    public enum ReviewKind { Replay, Week, Month }

    [Serializable] public sealed class RecallItem
    {
        public string prompt, correct, explanation, selected;
        public string[] options;
    }

    [Serializable] public sealed class ActivityReview
    {
        public string id, sourceId, startedUtc, completedUtc;
        public ReviewKind kind;
        public AttemptRecord replay;
        public List<RecallItem> items = new List<RecallItem>();
        public int CorrectCount => items.Count(q => q.selected == q.correct);
    }

    public sealed class ReviewedAction
    {
        public ObjectiveDefinition objective;
        public InteractionAction action;
        public bool correct;
        public string feedback;
    }

    public static class ActivityHistory
    {
        public static IEnumerable<AttemptRecord> Completed(ProgressSnapshot progress) => progress.attempts.Where(a =>
            a != null && a.status == AttemptStatus.Completed && a.userId == progress.userId && a.resetGeneration == progress.resetGeneration);

        public static DateTimeOffset? Date(string value) =>
            DateTimeOffset.TryParse(value, CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal | DateTimeStyles.AdjustToUniversal, out var result) ? result : (DateTimeOffset?)null;

        public static AttemptRecord Anchor(ProgressSnapshot progress, AttemptRecord source) => Completed(progress)
            .Where(a => a.scenarioId == source.scenarioId && a.contentVersion == source.contentVersion && Date(a.completedUtc).HasValue)
            .OrderBy(a => Date(a.completedUtc)).ThenBy(a => a.id, StringComparer.Ordinal).FirstOrDefault();

        public static DateTimeOffset? Due(AttemptRecord anchor, ReviewKind kind) =>
            anchor == null || kind == ReviewKind.Replay ? null : Date(anchor.completedUtc)?.AddDays(kind == ReviewKind.Week ? 7 : 30);

        public static List<ActivityReview> Reviews(ProgressSnapshot p) => p.reviews ?? (p.reviews = new List<ActivityReview>());

        public static ActivityReview Scheduled(ProgressSnapshot progress, AttemptRecord source, ReviewKind kind)
        {
            var ids = new HashSet<string>(Completed(progress).Where(a => a.scenarioId == source.scenarioId &&
                a.contentVersion == source.contentVersion).Select(a => a.id));
            return Reviews(progress).FirstOrDefault(r => r.kind == kind && ids.Contains(r.sourceId));
        }

        public static ActivityReview Start(ProgressSnapshot progress, AttemptRecord source, ScenarioVariant variant,
            ReviewKind kind, DateTimeOffset now, Func<ObjectiveDefinition,string> structureName)
        {
            source = source == null ? null : Completed(progress).FirstOrDefault(a => a.id == source.id && source.userId == progress.userId);
            if (source == null || variant == null ||
                variant.id != source.scenarioId || variant.version != source.contentVersion) return null;
            var reviews = Reviews(progress);
            if (kind != ReviewKind.Replay)
            {
                source = Anchor(progress, source);
                var due = Due(source, kind);
                if (!due.HasValue || now < due.Value) return null;
            }
            var previous = kind == ReviewKind.Replay ? reviews.FirstOrDefault(r => r.sourceId == source.id && r.kind == kind &&
                string.IsNullOrEmpty(r.completedUtc)) : Scheduled(progress, source, kind);
            if (previous != null) return previous;
            var review = new ActivityReview { id = Guid.NewGuid().ToString("N"), sourceId = source.id, kind = kind, startedUtc = now.UtcDateTime.ToString("o") };
            if (kind != ReviewKind.Replay)
            {
                review.items = RecallQuestions.Make(variant, kind, structureName, new Random(Guid.NewGuid().GetHashCode()));
                if (review.items.Count == 0) return null;
            }
            reviews.Add(review);
            return review;
        }

        public static bool Submit(ActivityReview review, int index, string choice, DateTimeOffset now)
        {
            if (review == null || review.kind == ReviewKind.Replay || !string.IsNullOrEmpty(review.completedUtc) ||
                index < 0 || index >= review.items.Count || index != review.items.FindIndex(q => string.IsNullOrEmpty(q.selected))) return false;
            var item = review.items[index];
            if (string.IsNullOrEmpty(choice) || !item.options.Contains(choice)) return false;
            item.selected = choice;
            if (index + 1 == review.items.Count) review.completedUtc = now.UtcDateTime.ToString("o");
            return true;
        }

        public static IEnumerable<ReviewedAction> Answers(AttemptRecord source, ScenarioVariant variant)
        {
            if (source.actions == null || variant == null || source.contentVersion != variant.version) yield break;
            var replay = new AssessmentEngine(variant, new AttemptRecord { contentVersion = source.contentVersion });
            foreach (var input in source.actions)
            {
                if (input == null) continue;
                var expected = replay.Current;
                var target = variant.objectives.FirstOrDefault(o => !replay.IsComplete(o.id) &&
                    o.action == input.kind && o.targetId == input.targetId && o.prerequisites.All(replay.IsComplete));
                int mistakes = replay.Attempt.mistakes;
                bool correct = replay.Apply(input.ReviewCopy());
                if (!correct && replay.Attempt.mistakes == mistakes) continue;
                bool ordered = variant.ordered || variant.difficulty == Difficulty.Easy || variant.mode == LearningMode.GuidedDissection;
                var objective = correct || !ordered ? target ?? expected : expected;
                yield return new ReviewedAction { objective = objective, action = input, correct = correct, feedback = replay.Feedback };
            }
        }
    }
}
