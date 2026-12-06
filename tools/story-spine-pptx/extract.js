/* Reads the content block of StorySpine.html and prints the slides as JSON
   for build.ps1, so the PowerPoint copy cannot drift from the web deck.
     node tools/story-spine-pptx/extract.js            (prints JSON)
   Each slide: kind, mins, h, sub, pass (writing), big, who, what, note, model, list (seven
   [stem, rest] pairs), table (compare), foot, side (the side column), notes. */
const fs = require("fs"), path = require("path"), vm = require("vm");
const html = fs.readFileSync(path.join(__dirname, "..", "..", "StorySpine.html"), "utf8");
const a = html.indexOf("const LESSON"), b = html.indexOf("/* ===================== end of content");
if(a < 0 || b < 0) throw new Error("StorySpine.html: content block not found");
const ctx = {};
vm.runInNewContext(html.slice(a, b) + "\nthis.out = {LESSON, SPINE, JOBS, EDWARD, SNOW, GROWN, SLIDES};", ctx);
const {LESSON, SPINE, JOBS, EDWARD, SNOW, GROWN, SLIDES} = ctx.out;

const bare = p => p.replace(/…$/, "");
const colName = s => s.col || (s.kind === "write" ? JOBS[s.step - 1][1] : bare(SPINE[s.step - 1]));
/* The same headings as render() in StorySpine.html. */
const PHASE = {warm:"Warm-up: in pairs, out loud", share:"Share", reveal:"What you just made is called a story spine",
               example:"A small story, same seven steps", compare:"Same arc, different size",
               write:"Table stories", read:"Read back", finish:"Finish"};
const total = SLIDES.reduce((t, s) => t + (s.mins || 0), 0);
if(total !== LESSON) throw new Error(`minutes add up to ${total}, not ${LESSON}`);

let start = 0;
const out = SLIDES.map((s, i) => {
  const o = {kind:s.kind, mins:s.mins || 0, h:PHASE[s.kind] || "", sub:"", foot:""};
  if(s.kind === "start"){
    o.h = "Writing Folio"; o.sub = "One hour";
    const name = {warm:"Warm-up in pairs", share:"Share with your table", reveal:"Two examples", example:"Two examples",
                  compare:"Two examples", write:"Write together", read:"Read back", finish:"Finish and hand in"};
    o.plan = [];
    SLIDES.forEach(x => { if(!x.mins) return; const last = o.plan[o.plan.length - 1];
      if(last && last[0] === name[x.kind]) last[1] += x.mins; else o.plan.push([name[x.kind], x.mins]); });
  } else if(s.kind === "reveal"){
    o.sub = EDWARD.title; o.foot = EDWARD.credit;
    o.list = EDWARD.classic.map((t, j) => { const p = bare(SPINE[j]); return t.startsWith(p) ? [p, t.slice(p.length)] : ["", t]; });
  } else if(s.kind === "example"){
    o.sub = SNOW.title + ": one knock at one door"; o.foot = SNOW.credit;
    const stems = ["", "Usually", "But this time", "Because of that", "Because of that", "Until finally", "Now"];
    o.list = SNOW.line.map((t, j) => t.startsWith(stems[j]) ? [stems[j], t.slice(stems[j].length)] : ["", t]);
  } else if(s.kind === "compare"){
    o.sub = "Your story can be either.";
    o.table = [["", EDWARD.title + ": a whole life, a whole town", SNOW.title + ": one knock at one door"]]
      .concat(JOBS.map((j, k) => [(k + 1) + "  " + j[1], EDWARD.line[k], SNOW.line[k]]));
    o.foot = `${EDWARD.credit}. ${SNOW.credit}.`;
  } else if(s.kind === "write"){
    o.h = `Table stories: step ${s.step} of 7`;
    o.sub = "One paragraph. Initials in the box.";
    o.pass = s.step > 1 ? "↻ Pass your sheet clockwise. Read the story so far." : "Start a story on your own sheet.";
    o.big = JOBS[s.step - 1][0]; o.what = s.what; o.note = s.note || "";
    o.model = ["Model (" + GROWN[s.step - 1][0].title + ")", GROWN[s.step - 1][1]];
  } else {
    if(s.kind === "warm" && s.step) o.sub = `Line ${s.step} of 7`;
    o.big = s.step ? SPINE[s.step - 1] : s.big;
    o.who = s.who ? "Partner " + s.who : "";
    o.what = s.what;
  }
  if(s.part){
    o.side = SLIDES.map((x, j) => [x, j]).filter(([x]) => x.part === s.part)
      .map(([x, j]) => ({t:colName(x), m:x.mins + " min", state: j < i ? "done" : j === i ? "now" : ""}));
  }
  const rows = (s.kind === "start" ? [] : [["Clock", `${s.mins} minute${s.mins === 1 ? "" : "s"}: minutes ${start} to ${start + s.mins} of ${LESSON}.`]]).concat(s.notes);
  if(s.kind === "start") rows.push(["In PowerPoint","Each slide moves on by itself when its time is up, with a soft gong. The bar under the minutes shrinks as the time runs out. Press S to pause the timings and S again to carry on. A click or the right arrow moves on early."]);
  o.notes = rows.map(r => r[0] + ": " + r[1]).join("\r");
  start += s.mins || 0;
  return o;
});
process.stdout.write(JSON.stringify({lesson:LESSON, slides:out}));
