using System;
using System.Collections.Generic;
using System.Linq;

namespace ThoraxLab.Learning
{
    public static class RecallQuestions
    {
        // Both forms test the same structure. Only use a prompt if the original activity taught that target.
        static readonly Dictionary<string, string[]> Prompts = new Dictionary<string, string[]> {
            { "FMA7486", new[] { "Which part forms the upper end of the sternum?", "The clavicles meet which part of the sternum?" } },
            { "FMA7487", new[] { "Name the long middle portion of the sternum.", "Which sternal segment lies between the manubrium and the xiphoid process?" } },
            { "FMA7488", new[] { "Which part forms the lower tip of the sternum?", "Following the body of the sternum downward, which small part comes next?" } },
            { "FMA7163", new[] { "Which layer covers the outside of the chest?", "Which layer would you encounter before subcutaneous fat when approaching from the surface?" } },
            { "MAL_RUL", new[] { "Which lobe occupies the apex of the right lung?", "Which right lung lobe lies above the horizontal fissure?" } },
            { "MAL_RML", new[] { "Which right lung lobe lies between its two fissures?", "Just below the horizontal fissure on the front of the right lung, which lobe do you see?" } },
            { "MAL_RLL", new[] { "Which right lung lobe forms most of its diaphragmatic surface?", "Looking at the back of the right lung below the oblique fissure, which lobe do you see?" } },
            { "REC_Right_Parietal_Pleura", new[] { "Which pleural layer lines the right chest wall?", "When viewed from inside the right thoracic cavity, which pleural layer covers the ribs?" } },
            { "REC_Right_Visceral_Pleura", new[] { "Which membrane adheres to the surface of the right lung?", "Which pleural layer follows the right lung into its fissures?" } },
            { "FMA7394", new[] { "Which airway divides into the two main bronchi?", "Trace either main bronchus back toward the larynx. Which shared airway do you reach?" } },
            { "FMA68418", new[] { "Which main airway branch enters the right lung?", "At the tracheal bifurcation, which main branch is usually wider and more vertical?" } },
            { "FMA7396", new[] { "Which main airway branch passes beneath the aortic arch?", "Which main bronchus is usually longer and more horizontal?" } },
            { "FMA50039", new[] { "Which coronary artery arises from the right aortic sinus?", "Which main coronary artery courses in the groove between the right atrium and right ventricle?" } },
            { "FMA50040", new[] { "Which main coronary artery typically divides into the circumflex and anterior interventricular branches?", "Trace the circumflex artery backward. Which main coronary artery does it join?" } },
            { "FMA4706", new[] { "Which large venous channel returns blood from the heart muscle to the right atrium?", "The great cardiac vein drains toward which venous channel on the posterior heart?" } },
            { "REC_Pericardium", new[] { "Which sac surrounds the heart?", "Before reaching the outer surface of the heart, which surrounding sac would you open?" } },
            { "FMA3736", new[] { "Which segment of the aorta leaves the left ventricle?", "Passing through the aortic valve and moving toward the arch, which aortic segment do you enter?" } },
            { "FMA3768", new[] { "Which curved segment joins the ascending and descending aorta?", "The vessels supplying the head and upper limbs branch from which curved aortic segment?" } },
            { "FMA8612", new[] { "Which vessel leaves the right ventricle before dividing toward the lungs?", "Trace the right and left pulmonary arteries back to their shared origin. Which vessel is it?" } },
            { "FMA7131", new[] { "Which muscular tube carries swallowed material through the thorax?", "Which digestive structure runs behind the trachea?" } },
            { "REC_Right_Phrenic_nerve", new[] { "Which nerve passes in front of the right lung root to supply the diaphragm?", "Which phrenic nerve descends beside the superior vena cava?" } },
            { "REC_Left_Phrenic_nerve", new[] { "Which nerve passes in front of the left lung root to supply the diaphragm?", "Which phrenic nerve crosses the aortic arch on its way to the diaphragm?" } }
        };

        public static List<RecallItem> Make(ScenarioVariant variant, ReviewKind kind,
            Func<ObjectiveDefinition,string> name, Random random)
        {
            bool month = kind == ReviewKind.Month;
            var items = new List<RecallItem>();
            if (variant.mode == LearningMode.AnatomyCases)
            {
                foreach (var o in variant.objectives.Where(o => o.action == ActionKind.ClinicalDecision))
                {
                    var answer = o.choices.First(c => c.id == o.toolId);
                    string prompt;
                    switch (o.targetId)
                    {
                        case "equipment:reason-mechanism": prompt = month ? "Which underlying anatomical change best explains this patient's findings?" : "Which mechanism did the specimen show?"; break;
                        case "equipment:reason-response": prompt = month ? "On reassessment, which structural change would show the intended response in this model?" : "What anatomical change was the activity designed to produce?"; break;
                        default: prompt = o.title + (month ? " — which response fits this case?" : " — what should you do next?"); break;
                    }
                    items.Add(new RecallItem { prompt = prompt, correct = answer.label, options = Shuffle(o.choices.Select(c => c.label), random), explanation = o.explanation });
                }
            }
            else
            {
                var targets = variant.objectives.GroupBy(o => o.targetId).Select(g => g.First()).ToArray();
                var names = targets.Select(name).Where(n => !string.IsNullOrWhiteSpace(n)).Distinct().ToArray();
                foreach (var o in targets.Where(o => Prompts.ContainsKey(o.targetId)).Take(5))
                {
                    var answer = name(o);
                    var distractors = Shuffle(names.Where(n => n != answer), random).Take(3);
                    items.Add(new RecallItem { prompt = Prompts[o.targetId][month ? 1 : 0], correct = answer,
                        options = Shuffle(distractors.Concat(new[] { answer }), random), explanation = "" });
                }
            }
            return Shuffle(items, random).ToList();
        }

        static T[] Shuffle<T>(IEnumerable<T> values, Random random)
        {
            var array = values.ToArray();
            for (int i = array.Length - 1; i > 0; i--)
            {
                int j = random.Next(i + 1);
                var temp = array[i]; array[i] = array[j]; array[j] = temp;
            }
            return array;
        }
    }
}
