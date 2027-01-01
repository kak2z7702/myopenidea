//! What a background subagent writes once its agent's turn is over, and what it must not be
//! mistaken for. The agent says exactly what the test puts in `say`, whenever it does.
use crate::common;
use ide_agent::{AgentConfigChoice, AgentPrompt, AgentStatus, Isolation, NewAgentTask, review::AgentReviewFile};
use ide_host::{Host, ops::agent::*};
use ide_workspace::SettingsScope;
use serde_json::{Value, json};
use std::{
    fs,
    path::{Path, PathBuf},
    process::Command,
    sync::Arc,
    time::Duration,
};

const AGENT: &str = r#"#!/bin/sh
dir=${0%/*}
(
    while [ -d "$dir" ]; do
        if [ -f "$dir/say" ]; then
            mv "$dir/say" "$dir/saying" && cat "$dir/saying" && mv "$dir/saying" "$dir/said"
        fi
        sleep 0.02
    done
) &
while IFS= read -r line; do
    case "$line" in
        *'"id":'*) rest=${line#*\"id\":}; id=${rest%%,*}; id=${id%%\}*} ;;
        *) continue ;;
    esac
    case "$line" in
        *'"method":"initialize"'*) result='{"protocolVersion":1,"agentCapabilities":{}}' ;;
        *'"method":"session/new"'*)
            result='{"sessionId":"review","configOptions":[{"id":"mode","category":"mode","type":"select","name":"Mode","currentValue":"bypassPermissions","options":[{"value":"default","name":"Default"},{"value":"bypassPermissions","name":"Bypass"}]}]}' ;;
        *'"method":"session/prompt"'*)
            touch "$dir/started"
            while [ -d "$dir" ] && [ ! -f "$dir/finish" ]; do sleep 0.02; done
            rm -f "$dir/finish"
            result='{"stopReason":"end_turn"}' ;;
        *) result='{}' ;;
    esac
    printf '{"jsonrpc":"2.0","id":%s,"result":%s}\n' "$id" "$result"
done
"#;

struct Fixture {
    host: Arc<Host>,
    root: PathBuf,
    base: PathBuf,
    id: String,
    _tmp: tempfile::TempDir,
}

fn git(root: &Path, args: &[&str]) {
    let output = Command::new("git").current_dir(root).args(args).output().unwrap();
    assert!(output.status.success(), "{args:?}: {}", String::from_utf8_lossy(&output.stderr));
}

async fn until(what: &str, mut condition: impl FnMut() -> bool) {
    let wait = async {
        while !condition() {
            tokio::time::sleep(Duration::from_millis(20)).await;
        }
    };
    assert!(tokio::time::timeout(Duration::from_secs(20), wait).await.is_ok(), "timed out: {what}");
}

impl Fixture {
    /// A project whose `a` holds `old`, and a task of it with its first turn under way.
    async fn start() -> Self {
        let tmp = tempfile::tempdir().unwrap();
        let base = ide_core::canonicalize(tmp.path()).unwrap();
        let root = base.join("project");
        fs::create_dir_all(&root).unwrap();
        for args in [
            &["init", "-q", "-b", "main"][..],
            &["config", "user.name", "Test"],
            &["config", "user.email", "test@example.invalid"],
            &["config", "commit.gpgsign", "false"],
        ] {
            git(&root, args);
        }
        fs::write(root.join("a"), "one\ntwo\nthree\n").unwrap();
        git(&root, &["add", "."]);
        git(&root, &["commit", "-qm", "base"]);
        let agents = base.join("config/agents");
        fs::create_dir_all(&agents).unwrap();
        let script = base.join("agent.sh");
        fs::write(&script, AGENT).unwrap();
        fs::write(
            agents.join("claude-acp.toml"),
            format!("command = \"/bin/sh\"\nargs = [{}]\n", serde_json::to_string(&script).unwrap()),
        )
        .unwrap();
        let host = Arc::new(Host::new(common::host_config(&base)));
        host.trust.decide(&root, true, false).unwrap();
        host.global_settings.set(SettingsScope::Global, "agents.reviewEdits", true.into()).unwrap();
        host.open_project("main", &root).unwrap();
        let task = agent_create(
            &host,
            "main",
            NewAgentTask {
                provider: "claude-acp".into(),
                config: vec![AgentConfigChoice { id: "mode".into(), value: "bypassPermissions".into() }],
                prompt: AgentPrompt { text: "Edit".into(), ..Default::default() },
                ..Default::default()
            },
        )
        .await
        .unwrap();
        assert_eq!(task.isolation, Isolation::Local);
        let f = Self { host, root, base, id: task.id, _tmp: tmp };
        f.prompted().await;
        f
    }

    async fn prompted(&self) {
        let started = self.base.join("started");
        until("the agent gets the prompt", || started.exists()).await;
        fs::remove_file(started).unwrap();
    }

    async fn say(&self, updates: &[(&str, Value)]) {
        let lines: String = updates
            .iter()
            .map(|(session, update)| {
                let params = json!({ "sessionId": session, "update": update });
                format!("{}\n", json!({ "jsonrpc": "2.0", "method": "session/update", "params": params }))
            })
            .collect();
        let said = self.base.join("said");
        let _ = fs::remove_file(&said);
        fs::write(self.base.join("next"), lines).unwrap();
        fs::rename(self.base.join("next"), self.base.join("say")).unwrap();
        until("the agent speaks", || said.exists()).await;
        tokio::time::sleep(Duration::from_millis(100)).await;
    }

    /// The list Claude Code sends as `background_tasks_changed`.
    async fn background(&self, kinds: &[&str]) {
        let tasks: Vec<_> = kinds.iter().map(|k| json!({ "task_id": format!("{k}-1"), "task_type": k })).collect();
        self.say(&[("review", json!({ "sessionUpdate": "openidea_background_tasks", "tasks": tasks }))]).await;
    }

    async fn launch_subagent(&self) {
        self.say(&[(
            "review",
            json!({ "sessionUpdate": "subagent_update", "sessionId": "child", "title": "general-purpose",
            "state": { "state": "running" } }),
        )])
        .await;
        self.background(&["local_agent"]).await;
    }

    /// The subagent's or (`review`) the agent's own Edit of `name`, with its file change.
    async fn edit(&self, session: &str, name: &str, text: &str) -> PathBuf {
        let path = self.root.join(name);
        let old = fs::read_to_string(&path).unwrap_or_default();
        let id = format!("edit-{name}-{}", text.len());
        self.say(&[(
            session,
            json!({ "sessionUpdate": "tool_call", "toolCallId": id, "kind": "edit", "title": "Edit",
            "status": "in_progress", "content": [{ "type": "diff", "path": path, "oldText": old, "newText": text }] }),
        )])
        .await;
        self.write(name, text);
        self.say(&[(session, json!({ "sessionUpdate": "tool_call_update", "toolCallId": id, "status": "completed" }))])
            .await;
        path
    }

    fn write(&self, name: &str, text: &str) -> PathBuf {
        let path = self.root.join(name);
        fs::write(&path, text).unwrap();
        self.host.project("main").unwrap().agents.notify_fs_changes(std::slice::from_ref(&path), false);
        path
    }

    async fn end_turn(&self) {
        fs::write(self.base.join("finish"), "").unwrap();
        let project = self.host.project("main").unwrap();
        until("the turn ends", || {
            project.agents.task_snapshot(&self.id).is_some_and(|t| t.status == AgentStatus::Ready)
        })
        .await;
    }

    /// The queue once the two seconds a write may wait for its author are over.
    async fn queue(&self) -> Vec<AgentReviewFile> {
        tokio::time::sleep(Duration::from_millis(2600)).await;
        agent_review_files(&self.host, "main").await.unwrap()
    }

    async fn queued(&self) -> Vec<String> {
        let files = self.queue().await;
        files.iter().map(|f| f.path.0.file_name().unwrap().to_string_lossy().into_owned()).collect()
    }
}

/// The control: the same subagent, the same edit, the turn still under way.
#[tokio::test(flavor = "multi_thread")]
async fn a_subagent_edit_during_the_turn_waits_for_review() {
    let f = Fixture::start().await;
    f.launch_subagent().await;
    f.edit("child", "a", "one\nTWO\nthree\n").await;
    assert_eq!(f.queued().await, ["a"]);
    f.end_turn().await;
    assert_eq!(f.queued().await, ["a"]);
}

/// The bug: the turn has ended, only the background subagent works.
#[tokio::test(flavor = "multi_thread")]
async fn a_background_subagent_edit_after_the_turn_waits_for_review() {
    let f = Fixture::start().await;
    f.launch_subagent().await;
    f.end_turn().await;
    f.edit("child", "a", "one\nTWO\nthree\n").await;
    assert_eq!(f.queued().await, ["a"]);
}

/// The same with a file already waiting: the subagent's line must not pass for accepted.
#[tokio::test(flavor = "multi_thread")]
async fn a_background_subagent_edit_of_a_waiting_file_waits_too() {
    let f = Fixture::start().await;
    f.launch_subagent().await;
    f.edit("review", "a", "ONE\ntwo\nthree\n").await;
    f.end_turn().await;
    assert_eq!(f.queued().await, ["a"]);
    let path = f.edit("child", "a", "ONE\ntwo\nTHREE\n").await;
    f.queue().await;
    let hunks = agent_review_hunks(&f.host, "main", path).await.unwrap().hunks;
    let old: Vec<_> = hunks.iter().map(|h| h.old_text.as_str()).collect();
    assert_eq!(old, ["one\n", "three\n"]);
}

/// A message sent while the subagent works starts a new turn, which covers its edits again.
#[tokio::test(flavor = "multi_thread")]
async fn a_subagent_edit_during_the_next_turn_waits_for_review() {
    let f = Fixture::start().await;
    f.launch_subagent().await;
    f.end_turn().await;
    agent_prompt(&f.host, "main", f.id.clone(), AgentPrompt { text: "More".into(), ..Default::default() }, false)
        .await
        .unwrap();
    f.prompted().await;
    f.edit("child", "a", "one\nTWO\nthree\n").await;
    assert_eq!(f.queued().await, ["a"]);
    f.end_turn().await;
}

/// Claude Code wakes itself to report its subagent: a turn of its own, without a message.
#[tokio::test(flavor = "multi_thread")]
async fn the_agents_edit_in_a_turn_it_started_itself_waits_for_review() {
    let f = Fixture::start().await;
    f.launch_subagent().await;
    f.end_turn().await;
    f.say(&[(
        "review",
        json!({ "sessionUpdate": "subagent_update", "sessionId": "child",
        "state": { "state": "idle", "stopReason": "end_turn" } }),
    )])
    .await;
    f.background(&[]).await;
    f.say(&[("review", json!({ "sessionUpdate": "openidea_session_state", "state": "running" }))]).await;
    let project = f.host.project("main").unwrap();
    until("the agent wakes", || project.agents.task_snapshot(&f.id).is_some_and(|t| t.status == AgentStatus::Running))
        .await;
    f.edit("review", "a", "one\nTWO\nthree\n").await;
    let queued = f.queued().await;
    f.say(&[("review", json!({ "sessionUpdate": "openidea_session_state", "state": "idle" }))]).await;
    assert_eq!(queued, ["a"]);
}

/// While only a background command runs, what changes is the user's.
#[tokio::test(flavor = "multi_thread")]
async fn a_user_edit_beside_a_background_command_is_not_reviewed() {
    let f = Fixture::start().await;
    f.background(&["local_bash"]).await;
    f.end_turn().await;
    f.write("a", "one\nmine\nthree\n");
    assert!(f.queued().await.is_empty());
}

/// A file no edit of the subagent names is not its own, though it works meanwhile.
#[tokio::test(flavor = "multi_thread")]
async fn a_user_edit_beside_a_background_subagent_is_not_reviewed() {
    let f = Fixture::start().await;
    f.launch_subagent().await;
    f.end_turn().await;
    f.write("a", "one\nmine\nthree\n");
    assert!(f.queued().await.is_empty());
}
