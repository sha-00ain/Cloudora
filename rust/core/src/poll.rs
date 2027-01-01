//! Poll creation from one line of text: `Question? | option | option | *correct option`.
//! A `*` in front of exactly one option turns the poll into a quiz.

#[derive(Debug, PartialEq, Eq)]
pub struct PollSpec {
    pub question: String,
    pub options: Vec<String>,
    /// Index of the correct option (quiz), if marked with `*`.
    pub correct: Option<usize>,
}

pub fn parse(text: &str) -> Option<PollSpec> {
    let mut parts = text.split('|').map(str::trim).filter(|p| !p.is_empty());
    let question = parts.next()?.to_string();
    let mut options = Vec::new();
    let mut correct = None;
    for p in parts {
        let (star, body) = match p.strip_prefix('*') {
            Some(rest) => (true, rest.trim()),
            None => (false, p),
        };
        if body.is_empty() {
            continue;
        }
        if star {
            if correct.is_some() {
                return None;
            }
            correct = Some(options.len());
        }
        options.push(body.to_string());
    }
    if question.chars().count() > 255 || !(2..=10).contains(&options.len()) {
        return None;
    }
    if options.iter().any(|o| o.chars().count() > 100) {
        return None;
    }
    Some(PollSpec {
        question,
        options,
        correct,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_polls_and_quizzes() {
        let p = parse("Lunch? | Rice | Noodles").unwrap();
        assert_eq!((p.options.len(), p.correct), (2, None));
        let q = parse("2+2? | 3 | *4 | 5").unwrap();
        assert_eq!((q.correct, q.options[1].as_str()), (Some(1), "4"));
        assert!(parse("only a question").is_none());
        assert!(parse("Q | one").is_none());
        assert!(parse("Q | *a | *b").is_none());
        assert!(parse(&format!("Q | {}", ["x"; 11].join("|"))).is_none());
    }
}
