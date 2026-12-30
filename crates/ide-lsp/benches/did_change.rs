//! `cargo bench -p ide-lsp`: an incremental LSP change on 1, 5 and 50 MB documents.

use criterion::{Criterion, black_box, criterion_group, criterion_main};
use ide_core::event::ServerStatus;
use ide_core::{CancellationToken, DocId, IdeEvent, LanguageId, Pos, Range};
use ide_jsonrpc::{Handler, Peer};
use ide_language::{LanguageConfig, LanguageRegistry, LanguageServerConfig};
use ide_lsp::{Launcher, LspManager};
use ide_text::AppliedChange;
use serde_json::{Value, json};
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};

struct MockServer {
    hover: bool,
}

impl Handler for MockServer {
    fn on_notification(&self, _method: &str, _params: Value) {}

    fn on_request(&self, method: &str, _params: Value) -> Result<Value, (i64, String)> {
        match method {
            "initialize" => Ok(json!({
                "capabilities": {
                    "hoverProvider": self.hover,
                    "textDocumentSync": { "openClose": true, "change": 2 }
                }
            })),
            "shutdown" => Ok(Value::Null),
            _ => Ok(Value::Null),
        }
    }
}

#[derive(Default)]
struct MockLauncher {
    hover: bool,
    servers: Mutex<Vec<Peer>>,
}

impl Launcher for MockLauncher {
    fn launch(
        &self,
        _config: &LanguageServerConfig,
        _root: &Path,
        handler: Arc<dyn Handler>,
        _on_stderr: Box<dyn Fn(String) + Send + Sync>,
    ) -> Result<Peer, ide_lsp::LaunchError> {
        let (server_io, client_io) = tokio::io::duplex(1 << 20);
        let (server_read, server_write) = tokio::io::split(server_io);
        let (client_read, client_write) = tokio::io::split(client_io);
        let server = Peer::connect(server_read, server_write, Arc::new(MockServer { hover: self.hover }));
        self.servers.lock().unwrap().push(server);
        Ok(Peer::connect(client_read, client_write, handler))
    }
}

fn server_config() -> LanguageServerConfig {
    LanguageServerConfig {
        name: "mock".into(),
        command: "mock".into(),
        args: vec![],
        env: Default::default(),
        requires_env: Vec::new(),
        root_markers: vec!["mock.toml".into()],
        require_root_marker: false,
        initialization_options: None,
        settings: None,
        install_hint: None,
        connect: None,
        fallback: false,
        replaces: Vec::new(),
        dynamic_documents: false,
        language_id: None,
        joins: None,
        files: Vec::new(),
        features: Vec::new(),
        code_action_kinds: Vec::new(),
        max_java: None,
        launch_error: None,
        tsserver_project: false,
        tsserver_project_extras: Default::default(),
        resync_on_configuration: false,
        ignored_progress_token_prefixes: vec![],
        display_name: None,
        pinned: None,
    }
}

fn language_config() -> LanguageConfig {
    LanguageConfig {
        id: LanguageId::new("mock"),
        name: "Mock".into(),
        extensions: vec!["mk".into()],
        filenames: vec![],
        first_line: None,
        line_comment: None,
        block_comment: None,
        indent: None,
        ui_mode: None,
        framework_ui_modes: Vec::new(),
        framework_files: Vec::new(),
        formatter: None,
        scratch_template: None,
        rainbow_brackets: Default::default(),
        editing: Default::default(),
        tree_sitter: None,
        language_servers: vec![server_config()],
        debugger: None,
    }
}

fn sample_text(bytes: usize) -> String {
    let mut text = String::with_capacity(bytes);
    let mut i = 0;
    while text.len() < bytes {
        text.push_str(&format!("    let value_{i} = compute({i});\n"));
        i += 1;
    }
    text
}

fn wait_until_ready(manager: &LspManager) {
    let deadline = std::time::Instant::now() + std::time::Duration::from_secs(10);
    while manager.servers().iter().all(|server| server.status != ServerStatus::Ready) {
        assert!(std::time::Instant::now() < deadline, "mock language server did not become ready");
        std::thread::sleep(std::time::Duration::from_millis(10));
    }
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum Case {
    Baseline,
    InjectionProvider,
    TwoDocs,
    HeldSnapshot,
}

fn bench(c: &mut Criterion) {
    for mb in [1, 5, 50] {
        for (suffix, case) in [
            ("", Case::Baseline),
            ("_injection_provider", Case::InjectionProvider),
            ("_two_docs", Case::TwoDocs),
            ("_held_snapshot", Case::HeldSnapshot),
        ] {
            let name = format!("lsp/did_change_incremental_{mb}mb{suffix}");
            bench_case(c, &name, case, mb << 20);
        }
    }
}

fn bench_case(c: &mut Criterion, name: &str, case: Case, bytes: usize) {
    let root = tempfile::tempdir().unwrap();
    let registry = Arc::new(LanguageRegistry::from_configs(vec![language_config()]));
    let manager = LspManager::with_launcher(
        root.path().to_owned(),
        registry,
        Arc::new(|_: IdeEvent| {}),
        Arc::new(MockLauncher { hover: case == Case::HeldSnapshot, ..Default::default() }),
    );
    if case == Case::InjectionProvider {
        manager.set_injection_provider(Arc::new(|_, _, _, _| Vec::new()));
    }
    let text = sample_text(bytes);
    let path: PathBuf = root.path().join("large.mk");
    std::fs::write(&path, &text).unwrap();
    let doc = DocId::next();
    manager.did_open(doc, &path, &LanguageId::new("mock"), 1, &text);
    if case == Case::TwoDocs {
        manager.did_open(DocId::next(), &path, &LanguageId::new("mock"), 1, &text);
    }
    wait_until_ready(&manager);

    let changes = [AppliedChange { range: Range::new(Pos::new(0, 4), Pos::new(0, 8)), text: "same".into() }];
    let mut version = 2;
    let mut edit = || {
        manager.did_change(doc, version, black_box(&changes), &|| unreachable!("valid incremental edit"));
        version = version.wrapping_add(1);
    };
    c.bench_function(name, |b| {
        if case != Case::HeldSnapshot {
            b.iter(&mut edit);
            return;
        }
        let runtime = tokio::runtime::Builder::new_current_thread().enable_all().build().unwrap();
        b.iter_custom(|iters| {
            runtime.block_on(async {
                let mut elapsed = std::time::Duration::ZERO;
                let mut remaining = iters;
                while remaining > 0 {
                    // Hover snapshots before its first await. Keep that future suspended
                    // across one edit, then finish it and snapshot the new version.
                    let mut hover = std::pin::pin!(manager.hover(doc, Pos::new(0, 4), CancellationToken::new()));
                    if let std::task::Poll::Ready(result) = futures::poll!(&mut hover) {
                        result.unwrap();
                        continue;
                    }
                    let start = std::time::Instant::now();
                    edit();
                    elapsed += start.elapsed();
                    hover.await.unwrap();
                    remaining -= 1;
                }
                elapsed
            })
        });
    });

    tokio::runtime::Runtime::new().unwrap().block_on(manager.shutdown_all());
}

criterion_group! {
    name = benches;
    config = Criterion::default()
        .sample_size(30)
        .warm_up_time(std::time::Duration::from_secs(1))
        .measurement_time(std::time::Duration::from_secs(3));
    targets = bench
}

criterion_main!(benches);
