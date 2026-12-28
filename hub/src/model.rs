//! What the apps show. Times are milliseconds since 1970.

use serde::{Deserialize, Serialize};
use serde_json::Value;

#[derive(Serialize, Deserialize, Default, Clone)]
#[serde(rename_all = "camelCase", default)]
pub struct Snapshot {
    pub version: u32,
    pub at: u64,
    pub hub: String,
    /// Empty when T3 Code answers; otherwise what the user should know.
    pub problem: String,
    pub needs: Vec<Need>,
    pub projects: Vec<Project>,
    pub updates: Vec<Update>,
    pub machines: Vec<Machine>,
    pub layer: Option<Layer>,
    pub agents: Vec<AgentChoice>,
    pub library: Library,
    /// Work the Board itself is doing now, such as `summary:<project>`.
    pub busy: Vec<String>,
    /// Board work that did not finish, by the same names, and why.
    pub failed: Vec<Fact>,
    pub settings: Settings,
    pub chief: Value,
}

#[derive(Serialize, Deserialize, Default, Clone)]
#[serde(rename_all = "camelCase", default)]
pub struct Settings {
    pub chat_agent: Option<crate::store::Agent>,
    pub summary_agent: String,
    pub auto_summaries: bool,
    /// Summaries written today, the most allowed in a day, and the tokens they used where the agent says.
    pub summaries_today: u32,
    pub summary_limit: u32,
    pub tokens_today: u64,
    pub summary_dollars_today: f64,
    pub summary_dollars_this_month: f64,
}

#[derive(Serialize, Deserialize, Default, Clone)]
#[serde(rename_all = "camelCase", default)]
pub struct Need {
    pub id: String,
    /// question, reply, task, failed, machine or connection
    pub kind: String,
    pub title: String,
    pub detail: String,
    pub project: String,
    pub thread: Option<ThreadRef>,
    pub questions: Vec<Value>,
    pub request: String,
}

#[derive(Serialize, Deserialize, Default, Clone, PartialEq, Eq, Hash)]
#[serde(rename_all = "camelCase", default)]
pub struct ThreadRef {
    pub environment: String,
    pub thread: String,
}

#[derive(Serialize, Deserialize, Default, Clone)]
#[serde(rename_all = "camelCase", default)]
pub struct Project {
    pub id: String,
    pub name: String,
    pub repo: String,
    pub places: Vec<Place>,
    /// running, waiting, idle or quiet
    pub state: String,
    pub now: String,
    pub updated_at: u64,
    pub sessions: Vec<Session>,
    pub pulls: Vec<Pull>,
    pub summary: Option<Summary>,
    pub design: Option<Design>,
    pub stack: Vec<Fact>,
    pub has_chat: bool,
    /// What the newest working session is doing this minute, in its agent's own words.
    pub doing: String,
    pub tasks: Vec<Task>,
    /// Merged pull requests and releases, newest first.
    pub shipped: Vec<Shipped>,
    /// When agents worked since yesterday, as [from, to].
    pub spans: Vec<[u64; 2]>,
}

#[derive(Serialize, Deserialize, Default, Clone)]
#[serde(rename_all = "camelCase", default)]
pub struct Task {
    pub id: String,
    pub title: String,
    /// Who has it, or what it waits for.
    pub note: String,
    /// doing, next, waiting, done or removed
    pub state: String,
    /// When it last moved.
    pub at: u64,
    /// It waits for the owner.
    pub you: bool,
    /// Added by the owner.
    pub mine: bool,
    /// The owner chose this state.
    pub set: bool,
    /// How many times in a row the agent left it out.
    pub missed: u32,
    /// The session it comes from, as the agent counts them.
    #[serde(skip_serializing)]
    pub n: usize,
    pub thread: Option<ThreadRef>,
}

#[derive(Serialize, Deserialize, Default, Clone)]
#[serde(rename_all = "camelCase", default)]
pub struct Shipped {
    /// pull or release
    pub kind: String,
    pub title: String,
    pub url: String,
    pub at: u64,
}

#[derive(Serialize, Deserialize, Default, Clone)]
#[serde(rename_all = "camelCase", default)]
pub struct Place {
    pub environment: String,
    pub machine: String,
    pub project_id: String,
    pub path: String,
}

#[derive(Serialize, Deserialize, Default, Clone)]
#[serde(rename_all = "camelCase", default)]
pub struct Session {
    pub at: ThreadRef,
    pub machine: String,
    pub title: String,
    /// running, waiting, question, done, failed or idle
    pub state: String,
    pub agent: String,
    pub model: String,
    pub updated_at: u64,
    pub helpers: u32,
    pub last: String,
    pub waiting_on: String,
    /// What it's doing this minute.
    pub doing: String,
    /// What it's for and where it is, in one sentence.
    pub about: String,
}

#[derive(Serialize, Deserialize, Default, Clone)]
#[serde(rename_all = "camelCase", default)]
pub struct Pull {
    pub repo: String,
    pub number: u64,
    pub title: String,
    pub url: String,
    /// passing, failing, running or none
    pub checks: String,
    pub draft: bool,
}

#[derive(Serialize, Deserialize, Default, Clone)]
#[serde(rename_all = "camelCase", default)]
pub struct Update {
    pub at: u64,
    pub project: String,
    pub text: String,
    pub agent: String,
    pub thread: ThreadRef,
}

#[derive(Serialize, Deserialize, Default, Clone)]
#[serde(rename_all = "camelCase", default)]
pub struct Machine {
    pub environment: String,
    pub name: String,
    pub system: String,
    pub cores: u32,
    pub cpu: f64,
    pub memory_free_gb: f64,
    pub memory_total_gb: f64,
    pub disk_free_gb: f64,
    /// ok, busy, low (disk) or away
    pub state: String,
    pub sessions: u32,
}

#[derive(Serialize, Deserialize, Default, Clone)]
#[serde(rename_all = "camelCase", default)]
pub struct Layer {
    pub machine: String,
    pub slots: u32,
    pub cores_usable: u32,
    pub cores: u32,
    pub jobs: Vec<LayerJob>,
    pub today: LayerDay,
    pub recent: Vec<LayerJob>,
    /// Heavy work on this machine that did not go through the queue.
    pub outside: Vec<String>,
}

#[derive(Serialize, Deserialize, Default, Clone)]
#[serde(rename_all = "camelCase", default)]
pub struct LayerJob {
    pub label: String,
    pub project: String,
    /// running, waiting or finished
    pub state: String,
    pub since: u64,
    pub waited_ms: u64,
    pub ran_ms: u64,
    pub usual_ms: u64,
    pub ok: bool,
}

#[derive(Serialize, Deserialize, Default, Clone)]
#[serde(rename_all = "camelCase", default)]
pub struct LayerDay {
    pub jobs: u32,
    pub waited: u32,
    pub longest_wait_ms: u64,
    pub longest_wait: String,
    pub by_project: Vec<LayerShare>,
}

#[derive(Serialize, Deserialize, Default, Clone)]
#[serde(rename_all = "camelCase", default)]
pub struct LayerShare {
    pub project: String,
    pub jobs: u32,
    pub ran_ms: u64,
    pub waited_ms: u64,
}

#[derive(Serialize, Deserialize, Default, Clone)]
#[serde(rename_all = "camelCase", default)]
pub struct AgentChoice {
    pub instance_id: String,
    pub name: String,
    pub models: Vec<ModelChoice>,
}

#[derive(Serialize, Deserialize, Default, Clone)]
#[serde(rename_all = "camelCase", default)]
pub struct ModelChoice {
    pub id: String,
    pub name: String,
}

#[derive(Serialize, Deserialize, Default, Clone, PartialEq, Debug)]
#[serde(rename_all = "camelCase", default)]
pub struct Fact {
    pub name: String,
    pub value: String,
}

#[derive(Serialize, Deserialize, Default, Clone)]
#[serde(rename_all = "camelCase", default)]
pub struct Summary {
    pub at: u64,
    pub agent: String,
    /// The same in one line, for lists.
    pub line: String,
    /// What is happening now.
    pub status: String,
    /// What the work is heading for.
    pub goal: String,
    /// One sentence for each session, by thread id.
    pub sessions: std::collections::BTreeMap<String, String>,
    /// Fingerprint of what the agent read, to avoid asking twice about the same thing.
    pub seen: String,
}

#[derive(Serialize, Deserialize, Default, Clone)]
#[serde(rename_all = "camelCase", default)]
pub struct Design {
    pub at: u64,
    pub agent: String,
    pub summary: String,
    pub colors: Vec<Color>,
    pub typography: String,
    pub spacing: String,
    pub components: Vec<String>,
}

#[derive(Serialize, Deserialize, Default, Clone)]
#[serde(rename_all = "camelCase", default)]
pub struct Color {
    pub name: String,
    pub hex: String,
}

/// The choices a new project can start from.
#[derive(Serialize, Deserialize, Default, Clone)]
#[serde(rename_all = "camelCase", default)]
pub struct Library {
    pub stacks: Vec<Stack>,
    pub designs: Vec<SavedDesign>,
    pub decisions: Vec<Decision>,
}

#[derive(Serialize, Deserialize, Default, Clone)]
#[serde(rename_all = "camelCase", default)]
pub struct Stack {
    pub id: String,
    pub name: String,
    pub parts: Vec<Fact>,
}

#[derive(Serialize, Deserialize, Default, Clone)]
#[serde(rename_all = "camelCase", default)]
pub struct SavedDesign {
    pub id: String,
    pub name: String,
    pub design: Design,
}

#[derive(Serialize, Deserialize, Default, Clone)]
#[serde(rename_all = "camelCase", default)]
pub struct Decision {
    pub id: String,
    pub title: String,
    pub text: String,
    /// Chosen by default for a new project.
    pub on: bool,
}

#[derive(Serialize, Deserialize, Default, Clone)]
#[serde(rename_all = "camelCase", default)]
pub struct ChatView {
    pub thread: Option<ThreadRef>,
    pub agent: String,
    pub model: String,
    pub working: bool,
    pub problem: String,
    pub messages: Vec<ChatMessage>,
}

#[derive(Serialize, Deserialize, Default, Clone)]
#[serde(rename_all = "camelCase", default)]
pub struct ChatMessage {
    pub id: String,
    pub mine: bool,
    pub text: String,
    pub at: u64,
}

#[derive(Deserialize, Default)]
#[serde(rename_all = "camelCase", default)]
pub struct NewProject {
    /// Made by the app, so sending twice never creates two projects.
    pub request: String,
    pub name: String,
    pub environment: String,
    pub goal: String,
    pub stack: Option<Stack>,
    pub design: Option<SavedDesign>,
    pub decisions: Vec<Decision>,
    pub agent: Option<crate::store::Agent>,
    /// Start an agent on the goal straight away.
    pub start: bool,
}
