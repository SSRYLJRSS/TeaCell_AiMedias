//! 超级搜索 AI 服务（FB5-05 §9）：自然语言 → SearchIntentV3 → QueryExpr / SearchPlanV3。
//! - 模型只输出分组概念事实源（组内 AND、组间 OR），后端生成并校验 QueryExpr；
//! - AI parse result 只返回 expr/排序/解释/warnings/resolvedTags，无扁平 query；
//! - 未知/歧义标签 → content 搜索 leaf 或 warning；强制不查询回收站；零数据库写入。

use rusqlite::Connection;
use serde::{Deserialize, Serialize};

use crate::db::libraries::VERIFIED_ASSET_SCOPE;
use crate::db::query_expr::{normalize_expr, LeafCond, QueryExpr};
use crate::db::search_query::{self, MetadataFilter};
use crate::db::settings::AiSettings;
use crate::db::tag_facets::FacetPromptContext;
use crate::db::tags;
use crate::error::{AppError, AppResult};
use crate::services::ai_cloud::{self, TextJsonTier};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Mutex;
use std::time::Instant;

mod guards;
mod parse;
mod plan;
mod prompt;
mod types;

pub use guards::*;
pub use parse::*;
pub use plan::*;
pub use prompt::*;
pub use types::*;

#[cfg(test)]
mod tests;
