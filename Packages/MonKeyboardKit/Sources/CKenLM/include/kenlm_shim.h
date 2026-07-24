#ifndef KENLM_SHIM_H
#define KENLM_SHIM_H

// Minimal C surface over the KenLM query runtime for the context-ranking
// trigram. The model's out-of-vocabulary token is the literal word "OOV"
// (see tools/build_lm.sh); unknown context words are mapped to it here.

#ifdef __cplusplus
extern "C" {
#endif

typedef struct mkb_lm mkb_lm;

// Memory-maps the binary model (lazy). Returns NULL on failure.
mkb_lm *mkb_lm_open(const char *path);
void mkb_lm_free(mkb_lm *lm);

// log10 P(word | context…), context oldest-first, sentence-start assumed
// before it. Returns NAN when `word` itself is not in the model's
// vocabulary — the caller should fall back to its unigram ranking.
float mkb_lm_score(const mkb_lm *lm, const char *const *context,
                   int context_count, const char *word);

#ifdef __cplusplus
}
#endif

#endif
