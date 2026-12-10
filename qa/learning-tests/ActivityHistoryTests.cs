using System;
using System.IO;
using System.Linq;
using System.Text.Json;
using ThoraxLab.Learning;

static class ActivityHistoryTests
{
    public static void Run(LearningCatalog catalog, Action<bool,string> check)
    {
        var options = new JsonSerializerOptions { IncludeFields = true };
        var t = new DateTimeOffset(2026, 1, 1, 12, 0, 0, TimeSpan.Zero);
        ScenarioVariant v = catalog.units.Single(u => u.id == "airways").variants.First();
        var a = new AttemptRecord { userId = "student", contentVersion = v.version, scenarioId = v.id, unitId = v.unitId,
            phase = SessionPhase.Assessment, mode = v.mode, difficulty = v.difficulty };
        var engine = new AssessmentEngine(v, a);
        InteractionAction Hit(ObjectiveDefinition o) => new InteractionAction { targetId = o.targetId, kind = o.action, contactVerified = true };
        engine.Apply(Hit(v.objectives[1]));
        foreach (var step in v.objectives) { engine.Apply(Hit(step)); engine.Apply(Hit(step)); }
        engine.Finish(); a.completedUtc = t.ToString("o");
        a.actions[0].sequence = 42;
        var original = JsonSerializer.Serialize(a, options);
        var answers = ActivityHistory.Answers(a, v).ToArray();
        check(answers.Length == v.objectives.Length + 1 && !answers[0].correct && answers[0].objective == v.objectives[0] &&
            answers.Skip(1).All(x => x.correct), "Exclude neutral repeated actions and show the scored mistake.");
        check(original == JsonSerializer.Serialize(a, options), "Opening history must leave the original evidence intact.");
        var p = new ProgressSnapshot { userId = a.userId };
        ProgressRules.AddAttempt(p, a);
        string Name(ObjectiveDefinition o) => o.targetId;
        ActivityReview Start(ReviewKind k, DateTimeOffset now) => ActivityHistory.Start(p, a, v, k, now, Name);
        check(Start(ReviewKind.Week,t.AddDays(7).AddTicks(-1)) == null, "Week review opened early.");
        var week = Start(ReviewKind.Week,t.AddDays(7));
        check(week != null && week == Start(ReviewKind.Week,t.AddDays(7)), "Only one weekly session at the UTC boundary.");
        check(Start(ReviewKind.Month,t.AddDays(30).AddTicks(-1)) == null,"Month check opened early.");
        var month = Start(ReviewKind.Month,t.AddDays(30));
        check(month != null && week.items.All(x => month.items.All(y => y.prompt != x.prompt)), "Matched alternate prompts for month check.");
        var q = month.items[0];
        check(!ActivityHistory.Submit(month,1,month.items[1].correct,t.AddDays(30)), "Cannot skip an item.");
        check(!ActivityHistory.Submit(month,0,"unlisted answer",t.AddDays(30)), "Only displayed choices accepted.");
        check(ActivityHistory.Submit(month,0,q.options.First(x => x != q.correct),t.AddDays(30)) &&
            !ActivityHistory.Submit(month,0,q.correct,t.AddDays(30)), "First submitted answer is final.");
        var dir = Path.Combine(Path.GetTempPath(), "anatome-recall-" + Guid.NewGuid().ToString("N"));
        try
        {
            var store = new AtomicFileStore<ProgressSnapshot>(Path.Combine(dir,"save"), x => JsonSerializer.Serialize(x,options),
                x => JsonSerializer.Deserialize<ProgressSnapshot>(x,options), x => { if (x.userId != a.userId) throw new InvalidDataException(); });
            store.Save(p); p = store.Load(() => null);
            month = Start(ReviewKind.Month,t.AddDays(31));
            check(month.items[0].selected == q.selected, "Resume after account data reload preserves first answer.");
            for (int i=1; i<month.items.Count; i++) ActivityHistory.Submit(month,i,month.items[i].correct,t.AddDays(31));
            check(month.CorrectCount == month.items.Count-1 && ActivityHistory.Date(month.completedUtc) == t.AddDays(31) &&
                Start(ReviewKind.Month,t.AddDays(50)) == month,"A completed follow-up has one dated, immutable result.");
            check(p.attempts.Count == 1 && JsonSerializer.Serialize(p.attempts[0],options) == original, "Original score and evidence survive reviews and restart.");
            var other = new ProgressSnapshot { userId = "other" };
            check(ActivityHistory.Start(other,a,v,ReviewKind.Replay,t,Name) == null, "Other accounts cannot start this source activity.");
            var replay = Start(ReviewKind.Replay,t.AddHours(1));
            check(replay != null && replay != month && replay.sourceId == a.id && p.attempts.Count == 1,"On-demand replay is independent.");
            ProgressRules.ApplyReset(p,1); check(p.reviews.Count == 0 && p.attempts.Count == 0, "Reset removes review evidence.");
        }
        finally { if (Directory.Exists(dir)) Directory.Delete(dir,true); }

        foreach (var variant in catalog.units.SelectMany(u => u.variants))
        foreach (var kind in new[] { ReviewKind.Week, ReviewKind.Month })
        {
            var items = RecallQuestions.Make(variant,kind,Name,new Random(91));
            check(items.Count >= 2 && items.All(x => !string.IsNullOrWhiteSpace(x.prompt) && x.options.Length >= 3 &&
                x.options.Count(o => o == x.correct) == 1 && x.options.Distinct().Count() == x.options.Length && x.selected == null),
                "Incomplete recall form for " + variant.id + " " + kind);
        }
    }
}
