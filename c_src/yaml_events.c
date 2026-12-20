/* A bounded event adapter for the same libyaml syntax parser Ruby Psych uses.
 * No YAML objects or input-dependent atoms are constructed here. */
#include <erl_nif.h>
#include <yaml.h>
#include <string.h>

#define MAX_BYTES (4 * 1024 * 1024)
#define MAX_DEPTH 64

typedef struct {
    ERL_NIF_TERM ok, error, invalid, unsupported, too_large, unavailable;
    ERL_NIF_TERM mapping, sequence, end_mapping, end_sequence, plain, string;
} atoms;

static int load(ErlNifEnv *env, void **data, ERL_NIF_TERM info)
{
    (void)info;
    atoms *a = enif_alloc(sizeof(*a));
    if (!a) return -1;

#define ATOM(field, name) a->field = enif_make_atom(env, name)
    ATOM(ok, "ok"); ATOM(error, "error");
    ATOM(invalid, "invalid_yaml"); ATOM(unsupported, "unsupported_yaml");
    ATOM(too_large, "file_too_large"); ATOM(unavailable, "yaml_parser_unavailable");
    ATOM(mapping, "mapping"); ATOM(sequence, "sequence");
    ATOM(end_mapping, "end_mapping"); ATOM(end_sequence, "end_sequence");
    ATOM(plain, "plain"); ATOM(string, "string");
#undef ATOM

    *data = a;
    return 0;
}

static void unload(ErlNifEnv *env, void *data)
{
    (void)env;
    enif_free(data);
}

static ERL_NIF_TERM events(ErlNifEnv *env, int argc, const ERL_NIF_TERM argv[])
{
    ErlNifBinary input;
    yaml_parser_t parser;
    const atoms *a = enif_priv_data(env);
    ERL_NIF_TERM tokens = enif_make_list(env, 0);
    ERL_NIF_TERM result = enif_make_tuple2(env, a->error, a->invalid);
    ERL_NIF_TERM unsupported = enif_make_tuple2(env, a->error, a->unsupported);
    unsigned int depth = 0, documents = 0;

    if (argc != 1 || !enif_inspect_binary(env, argv[0], &input))
        return enif_make_badarg(env);
    if (input.size > MAX_BYTES) return enif_make_tuple2(env, a->error, a->too_large);
    if (!yaml_parser_initialize(&parser)) return enif_make_tuple2(env, a->error, a->unavailable);

    yaml_parser_set_input_string(&parser, input.data, input.size);
    for (;;) {
        yaml_event_t event;
        ERL_NIF_TERM token = 0;
        int done = 0, rejected = 0;

        if (!yaml_parser_parse(&parser, &event)) {
            if (parser.error == YAML_MEMORY_ERROR)
                result = enif_make_tuple2(env, a->error, a->unavailable);
            break;
        }
        switch (event.type) {
        case YAML_DOCUMENT_START_EVENT:
            rejected = ++documents > 1 ||
                event.data.document_start.tag_directives.start !=
                event.data.document_start.tag_directives.end;
            break;
        case YAML_ALIAS_EVENT:
            rejected = 1;
            break;
        case YAML_MAPPING_START_EVENT:
            rejected = event.data.mapping_start.anchor || event.data.mapping_start.tag ||
                ++depth > MAX_DEPTH;
            token = a->mapping;
            break;
        case YAML_SEQUENCE_START_EVENT:
            rejected = event.data.sequence_start.anchor || event.data.sequence_start.tag ||
                ++depth > MAX_DEPTH;
            token = a->sequence;
            break;
        case YAML_MAPPING_END_EVENT:
            --depth;
            token = a->end_mapping;
            break;
        case YAML_SEQUENCE_END_EVENT:
            --depth;
            token = a->end_sequence;
            break;
        case YAML_SCALAR_EVENT: {
            const yaml_char_t *tag = event.data.scalar.tag;
            if (event.data.scalar.anchor ||
                (tag && strcmp((const char *)tag, "tag:yaml.org,2002:str") != 0)) {
                rejected = 1;
                break;
            }

            ERL_NIF_TERM text;
            size_t length = event.data.scalar.length;
            unsigned char *bytes = enif_make_new_binary(env, length, &text);
            if (length && !bytes) {
                yaml_event_delete(&event);
                yaml_parser_delete(&parser);
                return enif_make_tuple2(env, a->error, a->unavailable);
            }
            if (length) memcpy(bytes, event.data.scalar.value, length);
            ERL_NIF_TERM style = !tag && event.data.scalar.style == YAML_PLAIN_SCALAR_STYLE
                ? a->plain : a->string;
            token = enif_make_tuple2(env, style, text);
            break;
        }
        case YAML_STREAM_END_EVENT:
            done = 1;
            break;
        default:
            break;
        }
        yaml_event_delete(&event);

        if (rejected) {
            result = unsupported;
            break;
        }
        if (done) {
            ERL_NIF_TERM ordered;
            if (enif_make_reverse_list(env, tokens, &ordered))
                result = enif_make_tuple2(env, a->ok, ordered);
            break;
        }
        if (token) tokens = enif_make_list_cell(env, token, tokens);
    }
    yaml_parser_delete(&parser);
    return result;
}

static ErlNifFunc functions[] = {{"events", 1, events, ERL_NIF_DIRTY_JOB_CPU_BOUND}};
ERL_NIF_INIT(Elixir.ExCredentials.YAML.Native, functions, load, NULL, NULL, unload)
