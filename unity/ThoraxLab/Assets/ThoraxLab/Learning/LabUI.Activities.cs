using System;
using System.Collections.Generic;
using System.Linq;
using UnityEngine;
using static ThoraxLab.Learning.LabWidgets;

namespace ThoraxLab.Learning
{
    public sealed partial class LabUI
    {
        const int HistoryPageSize = 6;
        static readonly ReviewKind[] FollowUps = { ReviewKind.Month, ReviewKind.Week };
        static string ReviewName(ReviewKind kind) => kind == ReviewKind.Month ? "30-day retention check" :
            kind == ReviewKind.Week ? "7-day review" : "Practice replay";
        static string HistoryDate(string value) => ActivityHistory.Date(value)?.ToLocalTime().ToString("d MMM yyyy, HH:mm") ?? "Date unavailable";
        string UnitName(AttemptRecord a) => app.Catalog.units.FirstOrDefault(u => u.id == a.unitId)?.title ?? a.unitId;
        string ActivityName(AttemptRecord a) => UnitName(a) + " · " + ModeName(a.mode) + " · " + a.difficulty;
        AttemptRecord Original(string id) => ActivityHistory.Completed(app.Progress).FirstOrDefault(a => a.id == id);
        public void ShowMyActivities() => ActivityList(false, 0);

        List<(AttemptRecord source, ReviewKind kind)> DueReviews(List<AttemptRecord> originals)
        {
            var completed = new HashSet<(string, string, ReviewKind)>();
            var byId = originals.ToDictionary(a => a.id);
            foreach (var r in ActivityHistory.Reviews(app.Progress))
                if (!string.IsNullOrEmpty(r.completedUtc) && byId.TryGetValue(r.sourceId, out var a))
                    completed.Add((a.scenarioId, a.contentVersion, r.kind));
            var due = new List<(AttemptRecord source, ReviewKind kind)>();
            foreach (var group in originals.Where(a => ActivityHistory.Date(a.completedUtc).HasValue).GroupBy(a => (a.scenarioId, a.contentVersion)))
            {
                var anchor = group.OrderBy(a => ActivityHistory.Date(a.completedUtc)).ThenBy(a => a.id, StringComparer.Ordinal).First();
                if (app.HistoryVariant(anchor) == null) continue;
                foreach (var kind in FollowUps)
                    if (!completed.Contains((anchor.scenarioId, anchor.contentVersion, kind)) && ActivityHistory.Due(anchor, kind) <= DateTimeOffset.UtcNow)
                        due.Add((anchor, kind));
            }
            return due;
        }

        void ActivityList(bool dueOnly, int page)
        {
            if (app.Account.UserId == null && !app.Preview) { ShowSignIn(); return; }
            Page("My Activities", dueOnly ? "Reviews due" : "My Activities", back: ShowHub, backName: "Back to lab");
            var originals = ActivityHistory.Completed(app.Progress).OrderByDescending(a => ActivityHistory.Date(a.completedUtc)).ToList();
            var due = DueReviews(originals);
            if (dueOnly) Button(content, "All past activities", ShowMyActivities);
            else Button(content, "Reviews due (" + due.Count + ")", () => ActivityList(true, 0), due.Count > 0);
            if (dueOnly)
            {
                if (due.Count == 0) Text(content, "You're up to date. Open a past activity to see its review dates.", 23, Muted);
                foreach (var item in due.Skip(page * HistoryPageSize).Take(HistoryPageSize))
                {
                    Text(content, ActivityName(item.source), 23);
                    Button(content, ReviewName(item.kind), () => OpenReview(item.source, item.kind));
                }
            }
            else
            {
                if (originals.Count == 0) Text(content, "Finish a lesson, practice, or assessment to see your answers here.", 23, Muted);
                foreach (var a in originals.Skip(page * HistoryPageSize).Take(HistoryPageSize))
                {
                    Button(content, ActivityName(a), () => ShowActivityDetails(a.id));
                    Text(content, a.phase + " · " + a.score.ToString("0") + "% · " + HistoryDate(a.completedUtc), 21, Muted);
                }
            }
            HistoryPages(page, dueOnly ? due.Count : originals.Count, n => ActivityList(dueOnly, n));
            if (app.Preview) Text(content, "Guest history lasts for this session. Sign in to keep your reviews.", 21, Muted);
        }

        void HistoryPages(int page, int total, Action<int> open)
        {
            if (total <= HistoryPageSize) return;
            Text(content, "Page " + (page + 1) + " of " + ((total + HistoryPageSize - 1) / HistoryPageSize), 20, Muted);
            var row = Row(content, "Pages", 10);
            if (page > 0) Button(row, "Previous", () => open(page - 1));
            if ((page + 1) * HistoryPageSize < total) Button(row, "Next", () => open(page + 1));
        }

        public void ShowActivityDetails(string id)
        {
            var a = Original(id);
            if (a == null) { ShowMyActivities(); return; }
            Page("Activity history", UnitName(a), back: ShowMyActivities, backName: "My Activities");
            Text(content, ModeName(a.mode) + " · " + a.difficulty + " · " + a.phase, 24);
            Text(content, "Original score  " + a.score.ToString("0") + "%", 31, Accent);
            Text(content, HistoryDate(a.completedUtc), 21, Muted);
            Button(content, "Review my answers", () => ShowRecordedAnswers(a, null, 0));
            if (app.HistoryVariant(a) == null)
            {
                Text(content, "This curriculum version is archived. Its saved record is available above.", 22, Muted);
                return;
            }
            Button(content, "Try again", () => OpenReview(a, ReviewKind.Replay), true);
            var anchor = ActivityHistory.Anchor(app.Progress, a);
            foreach (var kind in FollowUps)
            {
                var review = ActivityHistory.Scheduled(app.Progress, a, kind);
                if (review != null && !string.IsNullOrEmpty(review.completedUtc))
                    Button(content, ReviewName(kind) + " · " + review.CorrectCount + "/" + review.items.Count, () => RecallResults(review));
                else
                {
                    var due = ActivityHistory.Due(anchor, kind);
                    bool ready = due.HasValue && due.Value <= DateTimeOffset.UtcNow;
                    string timing = ready ? (review == null ? " · Ready" : " · Continue") :
                        due.HasValue ? " · " + due.Value.ToLocalTime().ToString("d MMM, HH:mm") : " · Date unavailable";
                    Button(content, ReviewName(kind) + timing, () => OpenReview(a, kind), enabled: ready);
                }
            }
            foreach (var replay in ActivityHistory.Reviews(app.Progress).Where(r => r.sourceId == id &&
                         r.kind == ReviewKind.Replay && r.replay != null && !string.IsNullOrEmpty(r.completedUtc)).OrderByDescending(r => r.completedUtc))
            {
                Button(content, "Replay " + replay.replay.score.ToString("0") + "% · " + HistoryDate(replay.completedUtc),
                    () => ShowRecordedAnswers(a, replay, 0));
            }
            Text(content, "Review dates start at the first completion of this activity and difficulty. Review results are saved on this headset.", 20, Muted);
            ErrorArea();
        }

        void OpenReview(AttemptRecord a, ReviewKind kind)
        {
            var review = app.StartHistoryReview(a, kind);
            if (review == null) { app.Message("Review unavailable. Check the due date, headset tracking, and save status."); return; }
            if (kind != ReviewKind.Replay) ShowRecall(review);
        }

        void ShowRecordedAnswers(AttemptRecord source, ActivityReview review, int page)
        {
            if (Original(source.id) == null) { ShowMyActivities(); return; }
            var attempt = review == null ? source : review.replay;
            var v = app.HistoryVariant(source);
            Page("Recorded answers", review == null ? "Your original answers" : "Your replay answers",
                back: () => ShowActivityDetails(source.id), backName: "Back to activity");
            var answers = ActivityHistory.Answers(attempt, v).ToList();
            if (answers.Count == 0)
            {
                Text(content, "Detailed correct and wrong answers are unavailable for this record.", 23, Muted);
                foreach (var o in attempt.objectives ?? new List<ObjectiveResult>())
                    Text(content, (o.completed ? "Completed · " : "Unfinished · ") +
                        (v?.objectives.FirstOrDefault(step => step.id == o.objectiveId)?.title ?? o.objectiveId), 22);
                return;
            }
            foreach (var entry in answers.Skip(page * HistoryPageSize).Take(HistoryPageSize))
            {
                var o = entry.objective;
                Text(content, (entry.correct ? "Correct" : "Incorrect") + " · " + (o?.title ?? "Protected anatomy"), 25, entry.correct ? Accent : Ink);
                Text(content, "Your answer: " + DescribeAction(v, entry.action), 22);
                if (!entry.correct && o != null)
                {
                    Text(content, "Expected: " + (o.choices?.FirstOrDefault(c => c.id == o.toolId)?.label ?? o.instruction), 22, Accent);
                    var act = entry.action;
                    if (act.targetId == o.targetId && act.kind == o.action)
                    {
                        if (act.distance > o.maxDistance) Text(content, "Distance from target: " + (act.distance * 100).ToString("0.0") + " cm", 20, Muted);
                        if (act.angle > o.maxAngle) Text(content, "Placement angle: " + act.angle.ToString("0") + "°", 20, Muted);
                    }
                    if (!string.IsNullOrEmpty(entry.feedback)) Text(content, entry.feedback, 20, Muted);
                }
                else if (o != null && !string.IsNullOrEmpty(o.explanation)) Text(content, o.explanation, 20, Muted);
                Rule(content);
            }
            HistoryPages(page, answers.Count, n => ShowRecordedAnswers(source, review, n));
        }

        string DescribeAction(ScenarioVariant variant, InteractionAction a)
        {
            if (a.kind == ActionKind.ClinicalDecision)
            {
                var choice = variant.objectives.Where(o => o.targetId == a.targetId).SelectMany(o => o.choices ?? Array.Empty<DecisionOption>())
                    .FirstOrDefault(c => c.id == a.toolId);
                if (choice != null) return choice.label;
            }
            string target = !string.IsNullOrEmpty(a.targetId) && app.Structures.TryGetValue(a.targetId, out var s) ?
                s.record.name : (a.targetId ?? "Unknown target").Replace("equipment:", "").Replace('-', ' ');
            return string.IsNullOrEmpty(a.toolId) ? target : ProcedureWorkbench.FriendlyTool(a.toolId) + " · " + target;
        }

        void ShowRecall(ActivityReview r)
        {
            var a = Original(r.sourceId);
            if (a == null) { ShowMyActivities(); return; }
            if (!string.IsNullOrEmpty(r.completedUtc)) { RecallResults(r); return; }
            int index = r.items.FindIndex(q => string.IsNullOrEmpty(q.selected));
            if (index < 0) { RecallResults(r); return; }
            var item = r.items[index];
            Page("Recall question", ReviewName(r.kind), back: () => ShowActivityDetails(a.id), backName: "Save and leave");
            Text(content, UnitName(a) + " · Question " + (index + 1) + " of " + r.items.Count, 22, Muted);
            Text(content, item.prompt, 28);
            foreach (var option in item.options)
                Button(content, option, () => {
                    if (!app.AnswerRecall(r, index, option)) return;
                    if (r.kind == ReviewKind.Week)
                    {
                        Page("Review feedback", option == item.correct ? "Correct" : "Review this answer",
                            back: () => ShowActivityDetails(a.id), backName: "Back to activity");
                        RecallAnswer(item);
                        Button(content, index + 1 == r.items.Count ? "See result" : "Next question", () => ShowRecall(r), true);
                    }
                    else ShowRecall(r);
                });
            Text(content, r.kind == ReviewKind.Month ? "Submit one answer per question. Feedback appears after the check." :
                "Answer from memory, then review the feedback.", 20, Muted);
        }

        void RecallAnswer(RecallItem item)
        {
            Text(content, item.prompt, 23);
            Text(content, "Your answer: " + item.selected, 22);
            if (item.correct != item.selected) Text(content, "Correct answer: " + item.correct, 22, Accent);
            if (!string.IsNullOrEmpty(item.explanation)) Text(content, item.explanation, 21, Muted);
        }

        void RecallResults(ActivityReview r)
        {
            var a = Original(r.sourceId);
            if (a == null) { ShowMyActivities(); return; }
            Page("Recall results", ReviewName(r.kind), back: () => ShowActivityDetails(a.id), backName: "Back to activity");
            int percent = r.items.Count > 0 ? Mathf.RoundToInt(100f * r.CorrectCount / r.items.Count) : 0;
            Text(content, r.CorrectCount + " of " + r.items.Count + " correct on first submission · " +
                percent + "%", 27, Accent);
            Text(content, HistoryDate(r.completedUtc), 20, Muted);
            foreach (var item in r.items) { Rule(content); RecallAnswer(item); }
        }
    }
}
