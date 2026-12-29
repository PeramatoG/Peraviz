#include "document/mvr_document.h"
#include "document/mvr_inversion_xml.h"
#include <algorithm>
#include <cctype>
#include <functional>
#include <set>
#include <string_view>
namespace peraviz::document {
namespace {
// Accept XML 1.0 characters, including valid supplementary Unicode codepoints.
bool xml_character(uint32_t c) {
    return c == 9 || c == 10 || c == 13 || (c >= 32 && c <= 0xd7ff) || (c >= 0xe000 && c <= 0xfffd) ||
           (c >= 0x10000 && c <= 0x10ffff);
}
// Reject invalid/overlong UTF-8 rather than letting a permissive parser reinterpret source bytes.
bool utf8_xml(std::string_view text) {
    for (size_t i = 0; i < text.size();) {
        uint32_t c = uint8_t(text[i++]);
        int tails = 0;
        uint32_t minimum = 0;
        if (c >= 0xc2 && c <= 0xdf) {
            c &= 31;
            tails = 1;
            minimum = 0x80;
        } else if (c >= 0xe0 && c <= 0xef) {
            c &= 15;
            tails = 2;
            minimum = 0x800;
        } else if (c >= 0xf0 && c <= 0xf4) {
            c &= 7;
            tails = 3;
            minimum = 0x10000;
        } else if (c >= 128)
            return false;
        for (int j = 0; j < tails; ++j) {
            if (i == text.size() || (uint8_t(text[i]) & 0xc0) != 0x80)
                return false;
            c = (c << 6) | (uint8_t(text[i++]) & 63);
        }
        if (c < minimum || !xml_character(c))
            return false;
    }
    return true;
}
// Validate entity spelling outside comments/CDATA without expanding or normalizing the source.
bool entities(std::string_view text) {
    for (size_t i = 0; (i = text.find('&', i)) != std::string_view::npos; ++i) {
        const auto end = text.find(';', i + 1);
        if (end == std::string_view::npos || end - i > 32)
            return false;
        auto name = text.substr(i + 1, end - i - 1);
        if (name == "amp" || name == "lt" || name == "gt" || name == "quot" || name == "apos") {
            i = end;
            continue;
        }
        if (name.empty() || name.front() != '#')
            return false;
        size_t digit = 1;
        uint32_t value = 0, base = 10;
        if (digit < name.size() && name[digit] == 'x') {
            base = 16;
            ++digit;
        }
        if (digit == name.size())
            return false;
        for (; digit < name.size(); ++digit) {
            char c = name[digit];
            int v = c >= '0' && c <= '9'   ? c - '0'
                    : c >= 'a' && c <= 'f' ? c - 'a' + 10
                    : c >= 'A' && c <= 'F' ? c - 'A' + 10
                                           : -1;
            if (v < 0 || uint32_t(v) >= base || value > 0x10ffff / base)
                return false;
            value = value * base + uint32_t(v);
        }
        if (!xml_character(value))
            return false;
        i = end;
    }
    return true;
}
// Canonical UUID comparison is case-insensitive; source spelling is never rewritten.
std::string key(std::string text) {
    for (auto &c : text)
        c = char(std::tolower(static_cast<unsigned char>(c)));
    return text;
}
// Reject missing, synthetic and nil identifiers rather than matching display names.
bool canonical(const std::string &id) {
    if (id.size() != 36)
        return false;
    bool nonzero = false;
    for (size_t i = 0; i < id.size(); ++i) {
        if (i == 8 || i == 13 || i == 18 || i == 23) {
            if (id[i] != '-')
                return false;
        } else {
            if (!std::isxdigit(static_cast<unsigned char>(id[i])))
                return false;
            nonzero |= id[i] != '0';
        }
    }
    return nonzero;
}
} // namespace
// Retain an immutable disk snapshot and bounded source XML; no binary resources are materialized.
bool MvrDocument::open(const std::filesystem::path &source) {
    ++command_token_;
    revision_ = 0;
    cached_revision_ = ~uint64_t(0);
    cached_.clear();
    dirty_ = false;
    archive_snapshot_valid_ = false;
    fixtures_.clear();
    objects_.clear();
    dirty_count_ = 0;
    spans_.clear();
    history_.clear();
    last_group_ = 0;
    pending_.clear();
    cursor_ = 0;
    pending_kind_ = 0;
    original_xml_.clear();
    error_.clear();
    archive_error_.clear();
    std::error_code path_error;
    source_ = std::filesystem::absolute(source, path_error);
    if (path_error || source.empty())
        return fail("Choose a readable MVR source filename");
    lease_ = runtime_storage::create_session_cache_directory("mvr-document");
    if (!lease_.valid())
        return fail("Cannot create scene-owned document workspace");
    snapshot_ = lease_.path() / "original.mvr";
    std::error_code ec;
    if (!std::filesystem::copy_file(source_, snapshot_, std::filesystem::copy_options::none, ec))
        return fail("Cannot snapshot source MVR: " + ec.message());
    if (!inspect_archive(snapshot_, original_xml_, error_, &archive_snapshot_valid_)) {
        archive_error_ = error_;
        original_xml_.clear();
        return false;
    }
    archive_snapshot_valid_ = true;
    if (!parse()) {
        archive_error_ = error_;
        original_xml_.clear();
        return false;
    }
    serialized_xml_size_ = int64_t(original_xml_.size());
    return true;
}
// Keep the first actionable operation diagnostic available to the caller.
bool MvrDocument::fail(std::string message) {
    error_ = std::move(message);
    return false;
}
// Index lexical element ranges once and cross-check their preorder against a real XML parser.
bool MvrDocument::parse() {
    if (!utf8_xml(original_xml_))
        return fail("Invalid UTF-8 or XML characters; document cannot be edited safely");
    tinyxml2::XMLDocument dom;
    if (dom.Parse(original_xml_.data(), original_xml_.size()) != tinyxml2::XML_SUCCESS)
        return fail("Malformed scene XML");
    auto root = dom.RootElement();
    if (!root || std::string(root->Name()) != "GeneralSceneDescription" || root->Attribute("xmlns"))
        return fail("Editing requires unprefixed canonical MVR XML without a default namespace");
    if (root->IntAttribute("verMajor") != 1 || !root->Attribute("verMinor") ||
        root->IntAttribute("verMinor") < 0 || root->IntAttribute("verMinor") > 6)
        return fail("Unsupported MVR version for canonical editing (supported: 1.0–1.6)");
    auto scene = root->FirstChildElement("Scene");
    auto layers = scene ? scene->FirstChildElement("Layers") : nullptr;
    if (!scene || scene->NextSiblingElement("Scene") || !layers || layers->NextSiblingElement("Layers"))
        return fail("Editing requires one canonical Scene and Layers collection");
    auto declaration = dom.FirstChild() ? dom.FirstChild()->ToDeclaration() : nullptr;
    if (declaration) {
        std::string d = key(declaration->Value());
        auto enc = d.find("encoding");
        if (enc != std::string::npos && d.find("utf-8", enc) == std::string::npos)
            return fail("Editing requires UTF-8 XML");
    }
    std::vector<int> stack;
    size_t scanned = 0;
    for (size_t pos = 0; (pos = original_xml_.find('<', pos)) != std::string::npos;) {
        const size_t start = pos;
        if (!entities(std::string_view(original_xml_).substr(scanned, start - scanned)))
            return fail("Unsupported or malformed XML entity");
        if (original_xml_.compare(pos, 4, "<!--") == 0 || original_xml_.compare(pos, 9, "<![CDATA[") == 0 ||
            original_xml_.compare(pos, 2, "<?") == 0) {
            const std::string terminator = original_xml_.compare(pos, 4, "<!--") == 0        ? "-->"
                                           : original_xml_.compare(pos, 9, "<![CDATA[") == 0 ? "]]>"
                                                                                             : "?>";
            auto end = original_xml_.find(terminator, pos);
            if (end == std::string::npos)
                return fail("Unterminated XML token");
            pos = end + terminator.size();
            scanned = pos;
            continue;
        }
        if (original_xml_.compare(pos, 2, "<!") == 0)
            return fail("Unsupported XML declaration");
        char quote = 0;
        size_t end = pos + 1;
        for (; end < original_xml_.size(); ++end) {
            char c = original_xml_[end];
            if (quote) {
                if (c == quote)
                    quote = 0;
            } else if (c == '\'' || c == '"')
                quote = c;
            else if (c == '>')
                break;
        }
        if (end == original_xml_.size())
            return fail("Unterminated XML tag");
        if (!entities(std::string_view(original_xml_).substr(start, end - start + 1)))
            return fail("Unsupported XML attribute entity");
        bool closing = original_xml_[pos + 1] == '/';
        size_t begin = pos + (closing ? 2 : 1), name_end = begin;
        while (name_end < end && !std::isspace(static_cast<unsigned char>(original_xml_[name_end])) &&
               original_xml_[name_end] != '/' && original_xml_[name_end] != '>')
            ++name_end;
        const auto name = original_xml_.substr(begin, name_end - begin);
        if (closing) {
            if (stack.empty() || spans_[stack.back()].name != name)
                return fail("XML range validation failed");
            auto &span = spans_[stack.back()];
            span.close = start;
            span.end = end + 1;
            stack.pop_back();
        } else {
            ElementSpan span;
            span.start = start;
            span.content = end + 1;
            span.name = name;
            span.parent = stack.empty() ? -1 : stack.back();
            span.empty = original_xml_[end - 1] == '/';
            if (span.empty)
                span.close = start, span.end = end + 1;
            spans_.push_back(span);
            if (!span.empty)
                stack.push_back(int(spans_.size() - 1));
            if (stack.size() > 256 || spans_.size() > 500000)
                return fail("XML editing complexity bound exceeded");
        }
        pos = end + 1;
        scanned = pos;
    }
    if (!entities(std::string_view(original_xml_).substr(scanned)))
        return fail("Unsupported XML trailing entity");
    if (!stack.empty())
        return fail("Unclosed XML element");
    std::vector<const tinyxml2::XMLElement *> elements;
    std::function<void(const tinyxml2::XMLElement *)> visit = [&](auto node) {
        elements.push_back(node);
        for (auto c = node->FirstChildElement(); c; c = c->NextSiblingElement())
            visit(c);
    };
    visit(root);
    if (elements.size() != spans_.size())
        return fail("XML lexical/DOM identity mismatch");
    for (size_t i=0; i<elements.size(); ++i)
        if (spans_[i].name != elements[i]->Name())
            return fail("XML lexical/DOM order mismatch");
    index_objects(elements, layers);
    for (const SceneObject *object : scene_objects()) {
        if (object->type != "Fixture") continue;
        const size_t i=object->element;
        auto node=elements[i];
        Fixture f;
        f.element=i;
        f.uuid=object->uuid;
        f.reason=object->activation_reason;
        if (f.reason.empty() && spans_[i].empty)
            f.reason="Self-closing Fixture nodes are not editable in this phase";
        for (int axis = 0; axis < 2; ++axis) {
            const char *name = axis ? "DMXInvertTilt" : "DMXInvertPan";
            f.original[axis] = f.current[axis] = f.saved[axis] = read_inversion(node, name);
            if (!f.original[axis].valid)
                f.reason = f.original[axis].diagnostic;
            for (size_t j = i + 1; j < spans_.size() && spans_[j].start < spans_[i].end; ++j)
                if (spans_[j].parent == int(i) && spans_[j].name == name) {
                    f.fields[axis] = int(j);
                    const auto &field = spans_[j];
                    if (field.empty ||
                        original_xml_.substr(field.content, field.close - field.content).find('<') !=
                            std::string::npos)
                        f.reason = "Inversion field contains unsupported markup; preserving it requires a "
                                   "different editor";
                }
        }
        index_patch(f, node);
        index_mode(f, node);
        fixtures_[key(f.uuid)] = std::move(f);
    }
    return true;
}
// Indexes published MVR object types and the layer frames folded into their runtime roots.
void MvrDocument::index_objects(const std::vector<const tinyxml2::XMLElement *> &elements,
                                const tinyxml2::XMLElement *layers) {
    std::map<int, std::string> hierarchy;
    const std::map<std::string, std::string> types={
        {"layer","Layer"},{"fixture","Fixture"},{"truss","Truss"},{"support","Support"},
        {"sceneobject","SceneObject"},{"groupobject","GroupObject"}
    };
    std::map<std::string, int> counts, layer_counts;
    std::vector<int> declarations;
    std::vector<bool> admitted(elements.size(),false), legacy(elements.size(),false);
    for (int i=0; i<int(elements.size()); ++i) {
        const auto type=types.find(key(elements[i]->Name()));
        if (type==types.end()) continue;
        const int container=spans_[i].parent;
        if (container<0) continue;
        const int parent=spans_[container].parent;
        const bool layer=type->second=="Layer" && elements[container]==layers;
        const bool child=key(spans_[container].name)=="childlist" && parent>=0 &&
            (admitted[parent] || elements[parent]==layers);
        if (!layer && (!child || type->second=="Layer")) continue;
        admitted[i]=true;
        legacy[i]=type->second!=elements[i]->Name() ||
            (!layer && (spans_[container].name!="ChildList" || legacy[parent]));
        declarations.push_back(i);
        if (const char *uuid=elements[i]->Attribute("uuid")) {
            ++counts[key(uuid)];
            if (layer) ++layer_counts[key(uuid)];
        }
    }
    for (int i : declarations) {
        const auto *node=elements[i];
        const int container=spans_[i].parent;
        const int parent=spans_[container].parent;
        SceneObject object;
        object.type=types.at(key(node->Name()));
        object.element=i;
        object.layer=object.type=="Layer";
        if (!object.layer && hierarchy.count(parent)) {
            object.parent=hierarchy.at(parent);
            object.parent_element=parent;
        }
        if (const char *uuid=node->Attribute("uuid")) object.uuid=uuid;
        if (const char *name=node->Attribute("name")) object.name=name;
        else if (const char *legacy_name=node->Attribute("Name")) object.name=legacy_name;
        if (object.type=="Fixture") {
            for (const auto *id=node->FirstChildElement(); id; id=id->NextSiblingElement())
                if (key(id->Name())=="fixtureid" && id->GetText()) { object.fixture_id=id->GetText(); break; }
            if (object.fixture_id.empty())
                for (const auto *attribute=node->FirstAttribute(); attribute; attribute=attribute->Next())
                    if (key(attribute->Name())=="fixtureid") { object.fixture_id=attribute->Value(); break; }
        }
        const auto id=key(object.uuid);
        object.unique_uuid=canonical(object.uuid) && counts.at(id)==1;
        if (!canonical(object.uuid)) object.activation_reason="Missing or invalid canonical UUID.";
        else if (!object.unique_uuid)
            object.activation_reason=object.layer && layer_counts.at(id)>1 ? "UUID is duplicated among scene layers." :
                "UUID is duplicated among authored scene objects or layers.";
        else if (legacy[i]) object.activation_reason="Noncanonical element spelling in the object hierarchy.";
        for (int ancestor=i; ancestor>=0; ancestor=spans_[ancestor].parent)
            if (const auto *ns=elements[ancestor]->Attribute("xmlns"); ns && *ns)
                object.activation_reason="Foreign XML namespace in the object hierarchy.";
        object.activation_identity=object.activation_reason.empty();
        object.reason=object.activation_reason;
        if (!object.layer && object.parent.empty())
            object.reason="Canonical placement requires a containing MVR Layer.";
        if (spans_[i].empty && !object.layer) object.reason="Self-closing objects cannot be edited safely.";
        if (node->Attribute("Matrix") || node->Attribute("matrix"))
            object.reason="Legacy Matrix attributes cannot be edited as canonical Matrix children.";
        for (size_t j=i+1; j<spans_.size() && spans_[j].start < spans_[i].end; ++j) {
            const auto &field=spans_[j];
            if (field.parent!=int(i) || key(field.name)!="matrix") continue;
            if (field.name!="Matrix" || object.matrix_element>=0 || field.empty ||
                original_xml_.find('<',field.content)<field.close) {
                object.reason="Matrix field is duplicated, empty or contains XML markup.";
                break;
            }
            object.matrix_element=int(j);
            auto matrix=read_placement(std::string_view(original_xml_).substr(field.content,field.close-field.content));
            if (!matrix || !inverse(*matrix)) {
                object.reason="Matrix is malformed, singular or outside the supported numeric range.";
                break;
            }
            object.original={*matrix,true};
        }
        if (object.layer) {
            Placement elevation;
            elevation.columns[3][2]=object.original.matrix.columns[3][2];
            if (!(object.original.matrix==elevation)) object.reason="MVR Layer matrices support vertical elevation only.";
        }
        object.current=object.saved=object.original;
        // Layer frames and invalid ancestors use lexical keys distinct from editable object UUIDs.
        const std::string storage_key=object.unique_uuid && !object.layer?id:"#"+std::to_string(i);
        hierarchy[int(i)]=storage_key;
        objects_.emplace(storage_key,std::move(object));
    }
}

// Resolve source UUIDs independently of display names and generated geometry.
const SceneObject *MvrDocument::object(const std::string &uuid) const {
    if (!canonical(uuid)) return nullptr;
    const auto found=objects_.find(key(uuid));
    return found==objects_.end()?nullptr:&found->second;
}

// Compose only the indexed ancestors of the edited object.
std::optional<Placement> MvrDocument::parent_placement(const SceneObject &object, std::string *reason) const {
    Placement result;
    for (auto id=object.parent; !id.empty();) {
        const auto &ancestor=objects_.at(id);
        if (!ancestor.reason.empty()) {
            if (reason) *reason=ancestor.type+" "+ancestor.uuid+": "+ancestor.reason;
            return {};
        }
        result=compose(ancestor.current.matrix,result);
        id=ancestor.parent;
    }
    if (finite_placement(result)) return result;
    if (reason) *reason="Composed parent placement exceeds the supported numeric range.";
    return {};
}

// Return precise native placement for the requested coordinate space.
std::optional<Placement> MvrDocument::placement(const SceneObject &object, bool world, std::string *reason) const {
    if (!object.reason.empty()) {
        if (reason) *reason=object.reason;
        return {};
    }
    const auto parent=parent_placement(object,reason);
    if (!parent) return {};
    if (!inverse(*parent)) {
        if (reason) *reason="Composed parent matrix is singular or ill-conditioned.";
        return {};
    }
    const auto placed=world?compose(*parent,object.current.matrix):object.current.matrix;
    if (finite_placement(placed)) return placed;
    if (reason) *reason="Object placement exceeds the supported numeric range.";
    return {};
}

// Match the importer projection: the layer has no Godot node of its own.
std::optional<Placement> MvrDocument::presentation_placement(const SceneObject &object, const Placement &local) const {
    if (object.parent.empty()) return local;
    const auto &parent=objects_.at(object.parent);
    return parent.layer?compose(parent.current.matrix,local):local;
}

// Validate all targets before discarding descendants whose selected ancestors already move them.
std::vector<const SceneObject *> MvrDocument::selection_roots(const std::vector<std::string> &ids) {
    std::map<std::string,const SceneObject *> selected;
    for (const auto &id : ids) {
        const auto *node=object(id);
        std::string reason;
        if (!node || !placement(*node,false,&reason)) {
            fail(reason.empty()?"No editable placement for canonical object "+id+".":std::move(reason));
            return {};
        }
        selected.emplace(key(id),node);
    }
    std::vector<const SceneObject *> roots;
    for (const auto &[id,node] : selected) {
        auto ancestor=node->parent;
        while (!ancestor.empty() && !selected.count(ancestor)) ancestor=objects_.at(ancestor).parent;
        if (ancestor.empty()) roots.push_back(node);
    }
    return roots;
}

// Stage precise absolute matrices with a local revision precondition and shape preservation.
bool MvrDocument::prepare_transforms(const std::vector<TransformRequest> &requests, uint64_t expected_revision, bool preview) {
    cancel();
    error_.clear();
    if (!ready() || expected_revision!=revision_) return fail("Scene revision changed; refresh before applying placement.");
    if (requests.empty() || requests.size()>100000) return fail("Invalid placement selection.");
    std::vector<std::string> ids;
    for (const auto &request : requests) ids.push_back(request.uuid);
    const auto roots=selection_roots(ids);
    if (roots.size()!=requests.size()) {
        if (!error_.empty()) return false;
        return fail("Matrix batches require unique selection roots.");
    }
    for (const auto &request : requests) {
        const auto &node=*object(request.uuid);
        const auto &old=node.current.matrix;
        const auto parent=*parent_placement(node);
        if (!finite_placement(request.matrix) || !same_shape(old,request.matrix) ||
            !same_shape(compose(parent,old),compose(parent,request.matrix))) {
            cancel();
            return fail("Placement would change physical dimensions, shear or mirroring: "+node.uuid);
        }
        if (old==request.matrix) continue;
        Change change;
        change.uuid=node.uuid;
        change.kind=Change::Kind::Transform;
        change.matrix_before=node.current;
        change.matrix_after=request.matrix==node.original.matrix?node.original:MatrixValue{request.matrix,true};
        pending_.push_back(std::move(change));
    }
    if (preview) { pending_kind_=4; return true; }
    return validate_pending();
}

// Computes one world-space rigid group delta without staging or publishing an edit.
std::optional<std::vector<TransformRequest>> MvrDocument::relative_transforms(
        const std::vector<std::string> &ids,const Axis3 &delta_metres,const Axis3 &angles,const Axis3 &pivot_metres) {
    return rigid_transforms(ids,delta_metres,rotation(angles),pivot_metres,false);
}

// Plans one rigid world delta about either a shared pivot or each root's insertion point.
std::optional<std::vector<TransformRequest>> MvrDocument::rigid_transforms(
        const std::vector<std::string> &ids,const Axis3 &delta_metres,const Placement &rotation_delta,
        const Axis3 &pivot_metres,bool individual) {
    error_.clear();
    if (!ready() || ids.empty() || ids.size()>100000) { fail("Invalid placement selection."); return {}; }
    const auto roots=selection_roots(ids);
    if (roots.empty()) return {};
    if (!finite_placement(rotation_delta) || !same_shape(Placement{},rotation_delta)) {
        fail("Invalid world rotation."); return {};
    }
    const bool translated_only=rotation_delta==Placement{};
    std::vector<TransformRequest> changes;
    for (const auto *node:roots) {
        const auto parent=*parent_placement(*node);
        const auto world=compose(parent,node->current.matrix);
        Axis3 pivot=world.columns[3];
        if (!individual) for (int axis=0;axis<3;++axis) pivot[axis]=pivot_metres[axis]*1000.;
        auto delta=rotation_delta;
        const auto turned=transform_vector(delta,pivot);
        for (int axis=0;axis<3;++axis) delta.columns[3][axis]=delta_metres[axis]*1000.+pivot[axis]-turned[axis];
        if (!finite_placement(delta)) { fail("Invalid world placement delta."); return {}; }
        const auto parent_inverse=*inverse(parent);
        auto next=compose(parent_inverse,compose(delta,world));
        if (individual) {
            const auto translation=transform_vector(parent_inverse,
                {delta_metres[0]*1000.,delta_metres[1]*1000.,delta_metres[2]*1000.});
            for (int axis=0;axis<3;++axis) next.columns[3][axis]=node->current.matrix.columns[3][axis]+translation[axis];
        }
        if (translated_only) {
            for (int axis=0;axis<3;++axis) next.columns[axis]=node->current.matrix.columns[axis];
        }
        if (translated_only && delta_metres==Axis3{}) next=node->current.matrix;
        if (!same_shape(node->current.matrix,next)) {
            fail("World rotation would alter the local basis shape under the scaled parent of "+node->uuid);
            return {};
        }
        changes.push_back({node->uuid,next});
    }
    return changes;
}

// Change a single Inspector component while retaining the complete shape residual.
bool MvrDocument::prepare_component(const std::vector<std::string> &ids, bool world, bool rotate, int axis, double value) {
    cancel();
    error_.clear();
    if (!ready() || ids.empty() || ids.size()>100000 || axis<0 || axis>=3 || !std::isfinite(value) || std::abs(value)>1e12)
        return fail("Invalid placement component or selection.");
    const auto roots=selection_roots(ids);
    if (roots.empty()) return false;
    std::vector<TransformRequest> requests;
    for (const auto *node : roots) {
        const auto parent=world?*parent_placement(*node):Placement{};
        const auto old=compose(parent,node->current.matrix);
        Placement next=node->current.matrix;
        if (rotate) {
            const auto frame=orientation(old);
            if (!frame) return fail("Cannot extract orientation from "+node->uuid);
            auto angles=euler_degrees(*frame);
            const double angle=std::remainder(value,360.);
            if (std::abs(std::remainder(angle-angles[axis],360.))>1e-10) {
                angles[axis]=angle;
                const auto turned=compose(compose(rotation(angles),*inverse(*frame)),old);
                const auto local=compose(*inverse(parent),turned);
                for (int i=0; i<3; ++i) next.columns[i]=local.columns[i];
            }
        } else if (std::abs(old.columns[3][axis]-value*1000.)>1e-9) {
            auto moved=old;
            moved.columns[3][axis]=value*1000.;
            next.columns[3]=compose(*inverse(parent),moved).columns[3];
        }
        requests.push_back({node->uuid,next});
    }
    return prepare_transforms(requests,revision_);
}

// Splice Matrix content while retaining original basis bytes for translation-only edits.
std::optional<XmlEdit> MvrDocument::matrix_edit(const SceneObject &object, const MatrixValue &value) const {
    if (value==object.original) return {};
    std::string content;
    if (object.matrix_element>=0) {
        const auto &field=spans_[object.matrix_element];
        const auto source=original_xml_.substr(field.content,field.close-field.content);
        const auto offset=source.rfind('{');
        bool same_basis=offset!=std::string::npos;
        for (int i=0;i<3;++i) same_basis &= object.original.matrix.columns[i]==value.matrix.columns[i];
        if (same_basis) {
            const auto end=source.find('}',offset);
            return XmlEdit{field.content+offset,end-offset+1,write_column(value.matrix.columns[3])};
        }
        for (const auto &column:value.matrix.columns) content+=write_column(column);
        return XmlEdit{field.content,field.close-field.content,std::move(content)};
    }
    for (const auto &column:value.matrix.columns) content+=write_column(column);
    return XmlEdit{spans_[object.element].content,0,"<Matrix>"+content+"</Matrix>"};
}

// Index the canonical direct children and reject ambiguous or mixed-content declarations.
void MvrDocument::index_mode(Fixture &f, const tinyxml2::XMLElement *node) {
    auto *child = node->FirstChildElement();
    for (size_t i = f.element + 1; i < spans_.size() && spans_[i].start < spans_[f.element].end; ++i) {
        const auto &span = spans_[i];
        if (span.parent != int(f.element)) continue;
        const auto *element = child;
        child = child->NextSiblingElement();
        const auto name = key(span.name);
        if (name != "gdtfmode" && name != "gdtfspec") continue;
        const bool mode = name == "gdtfmode";
        int &index = mode ? f.mode_element : f.spec_element;
        if (index >= 0 || span.name != (mode ? "GDTFMode" : "GDTFSpec")) {
            f.mode_reason = "Duplicate or noncanonical GDTFSpec/GDTFMode child";
            continue;
        }
        index = int(i);
        const std::string value = element->GetText() ? element->GetText() : "";
        if (mode) f.original_mode = f.current_mode = f.saved_mode = {value, true};
        else f.gdtf_spec = value;
        if (element->Attribute("xmlns") || (mode && span.empty) ||
            original_xml_.find('<', span.content) < span.close) {
            f.mode_reason = "GDTFSpec/GDTFMode uses a self-closing value, namespace or mixed XML content";
        }
    }
    for (auto *attribute = node->FirstAttribute(); attribute; attribute = attribute->Next()) {
        const auto name = key(attribute->Name());
        if (name == "gdtfmode" || name == "gdtfspec")
            f.mode_reason = "Ambiguous attribute representation of GDTFSpec/GDTFMode";
    }
    if (f.gdtf_spec.empty() && f.mode_reason.empty())
        f.mode_reason = "Fixture has no canonical GDTFSpec";
}

// Escape only replacement text and insert a missing mode immediately after its source GDTFSpec.
std::vector<XmlEdit> MvrDocument::mode_edits(const Fixture &f, const ModeValue &state) const {
    if (state == f.original_mode || !state.present) return {};
    std::string escaped;
    for (char c : state.name) {
        switch (c) {
            case '&': escaped += "&amp;"; break;
            case '<': escaped += "&lt;"; break;
            case '>': escaped += "&gt;"; break;
            case '\r': escaped += "&#13;"; break;
            default: escaped += c; break;
        }
    }
    if (f.mode_element >= 0) {
        const auto &span = spans_[f.mode_element];
        return {{span.content, span.close - span.content, std::move(escaped)}};
    }
    return {{spans_[f.spec_element].end, 0, "<GDTFMode>" + escaped + "</GDTFMode>"}};
}

// Validate the exact proposed GDTF mode before staging a source-preserving instance edit.
bool MvrDocument::prepare_mode(const std::string &uuid, const std::string &name, const ModeValidator &validate,
                               const PatchState &additions, bool source_unbound, bool source_geometry) {
    cancel();
    error_.clear();
    const auto *f = fixture(uuid);
    if (!ready() || !f) return fail("Selection does not identify a canonical source Fixture");
    if (!f->reason.empty()) return fail(f->reason);
    if (!f->mode_reason.empty()) return fail(f->mode_reason);
    if (name.empty() || name.size() > 4096 || !utf8_xml(name))
        return fail("Proposed GDTF mode name is empty or cannot be represented safely in XML");
    if (f->current_mode == ModeValue{name, true} && additions.empty()) {
        pending_kind_ = 1;
        return true;
    }
    if (!validate) return fail("GDTF mode validation is unavailable");
    const auto diagnostic = validate(*f, name);
    if (!diagnostic.empty()) return fail(diagnostic);
    Change change;
    change.uuid = f->uuid;
    change.kind = Change::Kind::Mode;
    change.mode_before = f->current_mode;
    change.mode_after = {name, true};
    change.mode_before_unbound = source_unbound;
    change.mode_before_geometry = source_geometry;
    auto patch = f->current_patch;
    if (additions.size() > 4096 - patch.size()) return fail("A fixture may contain at most 4096 authored addresses");
    if (!additions.empty() && !f->patch_reason.empty()) return fail(f->patch_reason);
    std::set<int> breaks;
    for (const auto &entry : patch) breaks.insert(entry.break_id);
    for (auto entry : additions) {
        if (entry.break_id < 0 || !breaks.insert(entry.break_id).second)
            return fail("Duplicate or invalid MVR break assignment");
        if (entry.universe < 1 || entry.universe > 32768 || entry.address < 1 || entry.address > 512)
            return fail("Universe must be 1–32768 and address 1–512");
        entry = PatchEntry{entry.break_id, entry.universe, entry.address, -1, true, true,
                           std::to_string(entry.universe) + "." + std::to_string(entry.address)};
        patch.push_back(std::move(entry));
    }
    pending_.push_back(std::move(change));
    if (patch != f->current_patch) {
        Change addresses;
        addresses.uuid = f->uuid;
        addresses.kind = Change::Kind::Patch;
        addresses.patch_before = f->current_patch;
        addresses.patch_after = std::move(patch);
        pending_.push_back(std::move(addresses));
    }
    return validate_pending();
}

// Resolve only canonical indexed identities, never names or generated paths.
const Fixture *MvrDocument::fixture(const std::string &uuid) const {
    auto i = fixtures_.find(key(uuid));
    return i == fixtures_.end() ? nullptr : &i->second;
}
// Compute byte-size changes from indexed field ranges without copying or reparsing XML.
int64_t MvrDocument::size_delta(const Change &change) const {
    if (change.kind==Change::Kind::Activation || change.kind==Change::Kind::LocalAtmosphere) return 0;
    if (change.kind==Change::Kind::Transform) {
        const auto &node=objects_.at(key(change.uuid));
        const auto delta=[&](const MatrixValue &v) -> int64_t {
            const auto edit=matrix_edit(node,v);
            return edit?int64_t(edit->text.size())-int64_t(edit->length):0;
        };
        return delta(change.matrix_after)-delta(change.matrix_before);
    }
    const auto &f = fixtures_.at(key(change.uuid));
    if (change.kind == Change::Kind::Mode) {
        const auto delta = [&](const ModeValue &value) {
            int64_t size = 0;
            for (const auto &edit : mode_edits(f, value))
                size += int64_t(edit.text.size()) - int64_t(edit.length);
            return size;
        };
        return delta(change.mode_after) - delta(change.mode_before);
    }
    if (change.kind == Change::Kind::Patch) {
        const auto size = [&](const PatchState &state) {
            int64_t n = 0;
            for (const auto &edit : patch_edits(f, state))
                n += int64_t(edit.text.size()) - int64_t(edit.length);
            return n;
        };
        return size(change.patch_after) - size(change.patch_before);
    }
    const auto delta = [&](const Inversion &state) -> int64_t {
        if (state == f.original[change.axis])
            return 0;
        const int64_t text = state.value ? 4 : 5;
        if (f.fields[change.axis] >= 0) {
            const auto &span = spans_[f.fields[change.axis]];
            return text - int64_t(span.close - span.content);
        }
        return state.present
                   ? text +
                         int64_t(std::string(change.axis ? "DMXInvertTilt" : "DMXInvertPan").size() * 2 + 5)
                   : 0;
    };
    return delta(change.after) - delta(change.before);
}

// Validate the entire selection and stage one bounded atomic property command.
bool MvrDocument::prepare(const std::vector<std::string> &ids, int axis, bool value) {
    cancel();
    error_.clear();
    if (!ready())
        return fail(archive_error_.empty() ? "No editable MVR document" : archive_error_);
    if (axis < 0 || axis > 1 || ids.empty() || ids.size() > 100000)
        return fail("Invalid inversion command selection");
    std::set<std::string> seen;
    for (const auto &id : ids) {
        auto f = fixture(id);
        if (!f || !f->reason.empty()) {
            cancel();
            return fail(f ? f->reason : "Selection does not identify a canonical source Fixture: " + id);
        }
        if (!seen.insert(key(id)).second)
            continue;
        Inversion next;
        next.present = true;
        next.value = value;
        // A request for the existing effective value is a semantic no-op, preserving absence.
        if (f->current[axis].value != value)
            pending_.push_back({f->uuid, axis, f->current[axis], next});
    }
    return validate_pending();
}
// Bound staged history and serialized size before any runtime transaction.
bool MvrDocument::validate_pending() {
    size_t retained = pending_.size();
    size_t atmosphere_bytes = 0;
    const size_t retained_commands = cursor_ - (merging_atmosphere_ ? 1 : 0);
    for (size_t i = 0; i < retained_commands; ++i) {
        retained += history_[i].size();
        for (const auto &change : history_[i]) {
            retained += change.patch_before.size() + change.patch_after.size();
            atmosphere_bytes += change.atmosphere_before.size() + change.atmosphere_after.size();
        }
    }
    for (const auto &change : pending_) {
        retained += change.patch_before.size() + change.patch_after.size();
        atmosphere_bytes += (merging_atmosphere_ ? history_.back().front() : change).atmosphere_before.size() + change.atmosphere_after.size();
    }
    if (atmosphere_bytes > 32 * 1024 * 1024) {
        cancel();
        return fail("Project atmosphere history limit reached; save and reopen the project");
    }
    if (retained > 200000) {
        cancel();
        return fail("Undo change bound reached; save/reopen before more edits");
    }
    if (retained_commands >= 4096) {
        cancel();
        return fail("Undo command bound reached; save/reopen before more edits");
    }
    int64_t projected = serialized_xml_size_;
    for (const auto &change : pending_)
        projected += size_delta(change);
    if (projected > 32 * 1024 * 1024) {
        cancel();
        return fail("The edit would exceed the 32 MiB XML bound; reduce the selection or document size");
    }
    pending_kind_ = 1;
    return true;
}
// Returns lightweight views of admitted definitions in authored preorder.
std::vector<const SceneObject *> MvrDocument::scene_objects() const {
    std::vector<const SceneObject *> rows;
    rows.reserve(objects_.size());
    for (const auto &[key,object] : objects_) rows.push_back(&object);
    std::sort(rows.begin(),rows.end(),[](const auto *a,const auto *b) { return a->element<b->element; });
    return rows;
}

// Projects UUID-only activation ancestry without exposing XML or placement state.
std::vector<std::pair<std::string,std::string>> MvrDocument::activation_hierarchy() const {
    std::vector<std::pair<std::string,std::string>> hierarchy;
    for (const auto &[id,node]:objects_) {
        if (!node.activation_identity) continue;
        std::string parent;
        for (std::string ancestor=node.parent; !ancestor.empty();) {
            const auto &owner=objects_.at(ancestor);
            if (owner.activation_identity) {
                parent=key(owner.uuid);
                break;
            }
            ancestor=owner.parent;
        }
        hierarchy.emplace_back(key(node.uuid),std::move(parent));
    }
    return hierarchy;
}

// Stage project-local history descriptors. The project owns applicability and saved state.
bool MvrDocument::prepare_activation(const std::vector<Change> &changes) {
    cancel();
    error_.clear();
    if (!ready() || changes.size()>100000) return fail("Invalid project activation command.");
    std::set<std::string> seen;
    for (const auto &change:changes) {
        if (change.kind!=Change::Kind::Activation || !canonical(change.uuid) || !seen.insert(key(change.uuid)).second) {
            cancel();
            return fail("Invalid or repeated activation identity.");
        }
        if (change.enabled_before!=change.enabled_after) pending_.push_back(change);
    }
    return validate_pending();
}

// Keep project atmosphere edits in the common history without updating MVR XML.
bool MvrDocument::prepare_local_atmosphere(const std::string &before, const std::string &after, int64_t group) {
    cancel();
    error_.clear();
    if (!ready() || before.size() > 65536 || after.size() > 65536)
        return fail("Invalid or oversized local atmosphere edit");
    if (before != after) {
        Change change;
        change.kind = Change::Kind::LocalAtmosphere;
        pending_group_ = group;
        merging_atmosphere_ = group && group == last_group_ && cursor_ && cursor_ == history_.size() &&
            history_.back().front().atmosphere_after == before;
        change.atmosphere_before = before;
        change.atmosphere_after = after;
        pending_.push_back(std::move(change));
    }
    return validate_pending();
}

// Stage Undo or Redo without publishing any document/runtime state yet.
bool MvrDocument::prepare_history(bool redo) {
    cancel();
    error_.clear();
    if (redo ? !can_redo() : !can_undo())
        return fail("No document command available");
    pending_ = history_[redo ? cursor_ : cursor_ - 1];
    if (!redo)
        for (auto &change : pending_) {
            std::swap(change.before, change.after);
            std::swap(change.patch_before, change.patch_after);
            std::swap(change.mode_before, change.mode_after);
            std::swap(change.mode_before_unbound, change.mode_after_unbound);
            std::swap(change.mode_before_geometry, change.mode_after_geometry);
            std::swap(change.matrix_before, change.matrix_after);
            std::swap(change.enabled_before, change.enabled_after);
            std::swap(change.atmosphere_before, change.atmosphere_after);
        }
    pending_kind_ = redo ? 3 : 2;
    return true;
}
// Publish an already validated command after its native runtime transaction succeeds.
bool MvrDocument::commit() {
    if (!pending_kind_ || pending_kind_==4)
        return fail("No staged document command");
    if (pending_.empty()) {
        cancel();
        return true;
    }
    // Retain the gesture origin for Undo. Validation still sees each actual predecessor.
    last_group_ = pending_group_;
    if (merging_atmosphere_) {
        auto &entry = history_.back().front();
        entry.atmosphere_after = pending_.front().atmosphere_after;
        if (entry.atmosphere_after == entry.atmosphere_before) {
            history_.pop_back();
            --cursor_;
            last_group_ = 0;
        }
    } else if (pending_kind_ == 1) {
        history_.resize(cursor_);
        history_.push_back(pending_);
        ++cursor_;
    } else if (pending_kind_ == 2)
        --cursor_;
    else
        ++cursor_;
    if (pending_activation() || pending_local_atmosphere()) { cancel(); return true; }
    for (const auto &change : pending_) {
        if (change.kind==Change::Kind::Transform) {
            auto &node=objects_.at(key(change.uuid));
            dirty_count_-=!(node.current==node.saved);
            node.current=change.matrix_after;
            dirty_count_+=!(node.current==node.saved);
            continue;
        }
        auto &f = fixtures_.at(key(change.uuid));
        const auto fixture_dirty=[&] { return f.current!=f.saved || f.current_patch!=f.saved_patch || f.current_mode!=f.saved_mode; };
        dirty_count_-=fixture_dirty();
        if (change.kind == Change::Kind::Patch)
            f.current_patch = change.patch_after;
        else if (change.kind == Change::Kind::Mode)
            f.current_mode = change.mode_after;
        else
            f.current[change.axis] = change.after;
        dirty_count_+=fixture_dirty();
    }
    for (const auto &change : pending_)
        serialized_xml_size_ += size_delta(change);
    ++revision_;
    dirty_ = dirty_count_ != 0;
    cancel();
    return true;
}
// Abandon a staged command without modifying history, XML or canonical values.
void MvrDocument::cancel() {
    pending_group_ = 0;
    merging_atmosphere_ = false;
    ++command_token_;
    pending_.clear();
    pending_kind_ = 0;
}
// Record a successful PVZ save point; the original snapshot remains available for exact Undo.
void MvrDocument::mark_saved() {
    last_group_ = 0;
    for (auto &[id, f] : fixtures_) {
        f.saved = f.current;
        f.saved_patch = f.current_patch;
        f.saved_mode = f.current_mode;
    }
    for (auto &[id, node] : objects_) node.saved=node.current;
    dirty_count_=0;
    dirty_ = false;
}
// Splice only supported field text or new children; all other source bytes remain untouched.
std::string MvrDocument::xml() const {
    std::vector<XmlEdit> patches;
    for (const auto &[id,node] : objects_)
        if (auto edit=matrix_edit(node,node.current)) patches.push_back(std::move(*edit));
    for (const auto &[id, f] : fixtures_) {
        auto edits = patch_edits(f, f.current_patch);
        patches.insert(patches.end(), edits.begin(), edits.end());
        std::string insert;
        for (int axis = 0; axis < 2; ++axis) {
            if (f.current[axis] == f.original[axis])
                continue;
            const char *name = axis ? "DMXInvertTilt" : "DMXInvertPan";
            const std::string value = f.current[axis].value ? "true" : "false";
            if (f.fields[axis] >= 0) {
                auto &field = spans_[f.fields[axis]];
                patches.push_back({field.content, field.close - field.content, value});
            } else if (f.current[axis].present)
                insert += "<" + std::string(name) + ">" + value + "</" + name + ">";
        }
        if (!insert.empty())
            patches.push_back({spans_[f.element].close, 0, insert});
        // A mode inserted at the same source boundary belongs immediately after GDTFSpec.
        edits = mode_edits(f, f.current_mode);
        patches.insert(patches.end(), edits.begin(), edits.end());
    }
    std::stable_sort(patches.begin(), patches.end(),
                     [](const auto &a, const auto &b) { return a.start == b.start ? a.length > b.length : a.start > b.start; });
    std::string result = original_xml_;
    for (const auto &patch : patches)
        result.replace(patch.start, patch.length, patch.text);
    return result;
}
// Materialize one canonical archive per revision, shared by PVZ persistence and standalone export.
std::filesystem::path MvrDocument::canonical_archive() {
    error_.clear();
    if (!ready()) {
        error_ = archive_error_.empty() ? "No source document" : archive_error_;
        // Preserve the old opaque PVZ copy path, without authorizing edits or canonical MVR export.
        return archive_snapshot_valid_ ? snapshot_ : std::filesystem::path{};
    }
    if (cached_revision_ == revision_)
        return cached_;
    auto edited = xml();
    if (edited == original_xml_) {
        if (!cached_.empty() && cached_ != snapshot_) {
            std::error_code ec;
            std::filesystem::remove(cached_, ec);
        }
        cached_ = snapshot_;
        cached_revision_ = revision_;
        return cached_;
    }
    auto candidate = lease_.path() / ("canonical-" + std::to_string(revision_) + ".mvr");
    if (!write_archive(snapshot_, candidate, edited, true, error_))
        return {};
    if (!cached_.empty() && cached_ != snapshot_) {
        std::error_code ec;
        std::filesystem::remove(cached_, ec);
    }
    cached_ = candidate;
    cached_revision_ = revision_;
    return cached_;
}
// Copy the authoritative serialization; export and PVZ can never diverge into separate XML writers.
bool MvrDocument::export_mvr(const std::filesystem::path &destination) {
    error_.clear();
    if (!ready())
        return fail(archive_error_.empty() ? "No supported canonical MVR document" : archive_error_);
    const auto source = canonical_archive();
    if (source.empty())
        return false;
    std::error_code ec;
    const auto dest = std::filesystem::absolute(destination, ec);
    if (ec || destination.empty())
        return fail("Choose a valid new export filename");
    if (dest == source_ ||
        (std::filesystem::exists(dest, ec) && std::filesystem::equivalent(dest, source_, ec)))
        return fail("Export cannot overwrite the imported MVR; choose a new filename");
    return write_archive(source, dest, xml(), false, error_);
}
} // namespace peraviz::document
