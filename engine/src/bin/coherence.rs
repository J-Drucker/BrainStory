use std::io::{Read, Write};
fn main() {
    let mut input = String::new();
    let result = std::io::stdin()
        .read_to_string(&mut input)
        .map_err(|e| e.to_string())
        .and_then(|_| brainstory_engine::coherence::execute_json(&input));
    let (payload, code) = match result {
        Ok(result) => (serde_json::json!({"ok":true,"result":result}), 0),
        Err(error) => (serde_json::json!({"ok":false,"error":error}), 1),
    };
    let _ = writeln!(std::io::stdout(), "{payload}");
    std::process::exit(code);
}
