use axum::{routing::get, Router};

pub fn app() -> Router {
    Router::new().route("/", get(|| async { "ok" }))
}

pub async fn connect(url: &str) -> Result<sqlx::PgPool, sqlx::Error> {
    sqlx::PgPool::connect(url).await
}

#[tokio::main]
async fn main() {
    let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    axum::serve(listener, app()).await.unwrap();
}

#[cfg(test)]
mod tests {
    #[test]
    fn adds() {
        assert_eq!(2 + 2, 4);
    }
}
