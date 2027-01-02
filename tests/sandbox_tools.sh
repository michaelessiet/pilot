# Small real work with the tool $1, for code/fence_test.uni: it says "works" at the end when it did.
mkdir -p "$1-try" && cd "$1-try" || exit 1
case $1 in
git) git status --short; git log --oneline | wc -l; echo works ;;
cc) printf '#include <stdio.h>\nint main(void) { puts("works"); return 0; }\n' > a.c && cc a.c -o a && ./a ;;
python3) python3 -m venv v && v/bin/python -c 'import multiprocessing as m; m.Lock(); print("works")' ;;
node)
    cat > a.test.js <<'JS'
require("node:test")("a server of its own", async () => {
    const s = require("http").createServer((q, r) => r.end("works")).listen(0);
    await new Promise((r) => s.on("listening", r));
    console.log(await (await fetch("http://127.0.0.1:" + s.address().port)).text());
    s.close();
});
JS
    node --test a.test.js ;;
npm) npm init -y > /dev/null && npm install is-odd 2>&1 | tail -3; node -e 'if (require("is-odd")(3)) console.log("works")' ;;
cargo)
    cargo init -q --name hi . && echo 'itoa = "1"' >> Cargo.toml
    echo 'fn main() { println!("works {}", itoa::Buffer::new().format(1)); }' > src/main.rs && cargo run -q ;;
go) printf 'module g\ngo 1.20\n' > go.mod && printf 'package main\nfunc main() { println("works") }\n' > m.go && go run . ;;
swift)
    mkdir -p Sources/hi
    printf '// swift-tools-version:5.5\nimport PackageDescription\nlet package = Package(name: "hi", targets: [.executableTarget(name: "hi")])\n' > Package.swift
    echo 'print("works")' > Sources/hi/main.swift
    swift build --disable-sandbox 2>&1 | tail -4; .build/debug/hi ;;
esac
