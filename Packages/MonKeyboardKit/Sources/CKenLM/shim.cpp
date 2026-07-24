#include "include/kenlm_shim.h"

#include "lm/model.hh"
#include "lm/virtual_interface.hh"

#include <cmath>
#include <cstring>
#include <string>
#include <vector>

struct mkb_lm {
    lm::base::Model *model;
    lm::WordIndex oov;  // index of the literal "OOV" training token
};

extern "C" {

mkb_lm *mkb_lm_open(const char *path) {
    try {
        lm::ngram::Config config;
        config.load_method = util::LAZY;
        lm::base::Model *model = lm::ngram::LoadVirtual(path, config);
        if (!model) return nullptr;
        mkb_lm *lm = new mkb_lm;
        lm->model = model;
        lm->oov = model->BaseVocabulary().Index(StringPiece("OOV"));
        return lm;
    } catch (...) {
        return nullptr;
    }
}

void mkb_lm_free(mkb_lm *lm) {
    if (!lm) return;
    delete lm->model;
    delete lm;
}

float mkb_lm_score(const mkb_lm *lm, const char *const *context,
                   int context_count, const char *word) {
    if (!lm || !word) return NAN;
    const lm::base::Model &model = *lm->model;
    const lm::base::Vocabulary &vocab = model.BaseVocabulary();

    lm::WordIndex target = vocab.Index(StringPiece(word));
    if (target == vocab.NotFound() || target == lm->oov) return NAN;

    std::vector<char> state(model.StateSize());
    std::vector<char> scratch(model.StateSize());
    std::memcpy(state.data(), model.BeginSentenceMemory(), model.StateSize());
    for (int i = 0; i < context_count; ++i) {
        lm::WordIndex index = vocab.Index(StringPiece(context[i]));
        if (index == vocab.NotFound()) index = lm->oov;
        model.BaseScore(state.data(), index, scratch.data());
        state.swap(scratch);
    }
    return model.BaseScore(state.data(), target, scratch.data());
}

}  // extern "C"
