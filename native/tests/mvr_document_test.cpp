#include "archive/zip_archive.h"
#include "document/mvr_document.h"
#include <cstring>
#include <fstream>
#include <iostream>
using peraviz::document::MvrDocument;
namespace {
// Report source-preservation failures without changing the existing test infrastructure.
bool check(bool value, const char *message) {
    if (!value)
        std::cerr << message << '\n';
    return value;
}
// Read binary test outputs for exact archive comparisons.
std::string bytes(const std::filesystem::path &p) {
    std::ifstream in(p, std::ios::binary);
    return {std::istreambuf_iterator<char>(in), {}};
}
// Generate public synthetic MVRs with unknown XML, namespace extensions and large repeated resources.
bool archive(const std::filesystem::path &p, const std::string &body, const std::string &extra = {},
             const std::string &group_matrix = "{1,0,0}{0,1,0}{0,0,1}{1,2,3}",
             const std::string &additional_layers = {}) {
    peraviz::archive::ZipArchive zip;
    if (!zip.open_create_or_modify(p))
        return false;
    const std::string xml =
        "<?xml version='1.0' encoding='UTF-8'?><GeneralSceneDescription verMajor='1' verMinor='6' "
        "xmlns:x='urn:vendor' x:extra='untouched'><UserData><Data provider='Other'><x:Thing>&amp; "
        "preserved</x:Thing></Data><Data provider='Perastage'><PerastageLayerAppearance uuid='33333333-3333-4333-8333-333333333333'/></Data>"
        "</UserData><Scene><Layers><Layer uuid='33333333-3333-4333-8333-333333333333'><Matrix>{1,0,0}{0,1,0}{0,0,1}{0,0,1000}</Matrix><ChildList><GroupObject "
        "uuid='44444444-4444-4444-8444-444444444444' name='Éclairage'><Matrix>" + group_matrix + "</Matrix><ChildList>" +
        body + "</ChildList></GroupObject></ChildList></Layer>" + additional_layers + "</Layers></Scene></GeneralSceneDescription>";
    return zip.write_file("GeneralSceneDescription.xml", xml) &&
           zip.write_file("géométrie.bin", std::string(3 * 1024 * 1024, 'Z')) &&
           zip.write_file("type.gdtf", "immutable GDTF") &&
           (extra.empty() || zip.write_file(extra, "unsafe")) && zip.close();
}
const std::string a = "11111111-1111-4111-8111-111111111111", b = "22222222-2222-4222-8222-222222222222";
// Create a canonical fixture while preserving ordered numbered breaks and vendor-owned fields.
std::string fixture(const std::string &id, const std::string &fields = {}) {
    return "<Fixture uuid='" + id +
           "' name='光 &amp; Amber' "
           "x:data='keep'><GDTFSpec>type.gdtf</GDTFSpec><GDTFMode>Mode</GDTFMode><Addresses><Address "
           "break='2'>513</Address><Address "
           "break='0'>7</Address></Addresses><x:Unknown><![CDATA[<exact>]]></x:Unknown>" +
           fields + "</Fixture>";
}
// Exercises shape-preserving canonical placement, atomic history and exact XML restoration.
bool test_placement(const std::filesystem::path &root) {
    using namespace peraviz::document;
    const std::string source_matrix=" {2.0, 0,0}{0.25,3,0}{0,0,-4}{250, 200,300} ";
    const auto p=root/"placement.mvr";
    const std::string group="44444444-4444-4444-8444-444444444444";
    const std::string layer="33333333-3333-4333-8333-333333333333";
    if (!archive(p,fixture(a,"<Matrix>"+source_matrix+"</Matrix>")+fixture(b))) return false;
    MvrDocument doc;
    if (!check(doc.open(p) && doc.object(a) && doc.object(group),"Indexes canonical objects and their group hierarchy")) return false;
    const auto source=doc.xml();
    const auto original=doc.object(a)->current.matrix;
    const auto world=doc.placement(*doc.object(a),true);
    if (!check(world && world->columns[3]==Axis3{251,202,1303},"World placement composes group and elevation despite a vendor layer reference")) return false;
    if (!check(!doc.prepare_component({a,layer},false,false,0,1.) && doc.revision()==0 && doc.xml()==source,
               "Layer and mixed invalid targets reject atomically")) return false;
    if (!check(!doc.prepare_component({a},false,false,0,std::numeric_limits<double>::infinity()),"Non-finite edits are rejected")) return false;
    if (!check(doc.prepare_component({a},false,false,0,0.25) && doc.commit() &&
               doc.revision()==0 && !doc.can_undo() && doc.xml()==source,"A placement no-op preserves revision, history and source")) return false;
    if (!check(doc.prepare_component({a,b},true,false,2,2.5) && doc.pending().size()==2 && doc.commit() && doc.revision()==1,
               "A batch makes one revision for two objects")) return false;
    if (!check(doc.xml().find(" {2.0, 0,0}{0.25,3,0}{0,0,-4}{250,200,1497} ")!=std::string::npos &&
               doc.placement(*doc.object(b),true)->columns[3][2]==2500,
               "Translation preserves source basis spelling and inserts optional Matrix for an addressless object")) return false;
    if (!check(doc.prepare_history(false) && doc.commit() && doc.xml()==source &&
               !doc.object(b)->current.present && !doc.dirty(),"Undo restores original Matrix representation and absence")) return false;
    if (!check(doc.prepare_history(true) && doc.commit() && doc.dirty(),"Redo restores both placements")) return false;
    doc.mark_saved();
    for (int i=0;i<30;++i) {
        if (!check(doc.prepare_component({a},false,true,i%3,25.+i) && doc.commit() &&
                   same_shape(original,doc.object(a)->current.matrix),"Rotation preserves shear, mirroring and dimensions on each axis")) return false;
    }
    const auto turn=axis_rotation({0.,0.,1.},1.57079632679489661923);
    if (!check(turn && std::abs(turn->columns[0][0])<1e-12 && turn->columns[0][1]>0.999999,
               "Axis-angle follows right-handed MVR rotation")) return false;
    const auto own=doc.rigid_transforms({a,b},{},*turn,{},true);
    if (!check(own && own->size()==2 &&
               own->at(0).matrix.columns[3]==doc.object(a)->current.matrix.columns[3] &&
               own->at(1).matrix.columns[3]==doc.object(b)->current.matrix.columns[3],
               "Individual origins remain fixed during shared-axis rotation")) return false;
    const auto rev=doc.revision();
    if (!check(!doc.prepare_transforms({{a,original}},rev-1) && doc.revision()==rev,"Stale external revision is rejected")) return false;
    const auto relative=doc.relative_transforms({group,a},{1.,2.,3.},{0.,0.,90.},{1.,0.,0.});
    if (!check(relative && relative->size()==1 && relative->front().uuid==group &&
               doc.prepare_transforms(*relative,rev) && doc.commit(),"Shared world pivot produces one selected root change")) return false;
    if (!check(doc.export_mvr(root/"placement-export.mvr"),"Canonical placement exports")) return false;
    MvrDocument reopened;
    if (!check(reopened.open(root/"placement-export.mvr") &&
               reopened.object(a)->current.matrix==doc.object(a)->current.matrix &&
               reopened.object(b)->current.matrix==doc.object(b)->current.matrix,"Reopen preserves round-trip double placement")) return false;
    return check(doc.prepare({a},0,true) && doc.commit() && doc.prepare_history(false) && doc.commit() &&
                 doc.object(a)->current.matrix==reopened.object(a)->current.matrix,"Inversion interleaves with placement without modifying it");
}

// Proves world editing for rotated/scaled ancestors and guards against non-rigid conjugation.
bool test_placement_parents(const std::filesystem::path &root) {
    using namespace peraviz::document;
    const auto scaled=root/"scaled.mvr";
    if (!archive(scaled,fixture(a),{},"{0,2,0}{-3,0,0}{0,0,4}{100,200,300}")) return false;
    MvrDocument doc;
    if (!check(doc.open(scaled) && doc.prepare_component({a},true,false,0,-2.9) && doc.commit(),
               "World translation uses the inverse of a rotated nonuniform parent")) return false;
    const auto &child=*doc.object(a);
    if (!check(std::abs(child.current.matrix.columns[3][1]-1000)<1e-9 &&
               std::abs(doc.placement(child,true)->columns[3][0]+2900)<1e-9,
               "World-to-local conversion preserves untouched coordinates")) return false;
    const auto revision=doc.revision();
    if (!check(!doc.prepare_component({a},true,true,2,45) && doc.revision()==revision,
               "World rotation rejects local shear/size changes under anisotropic ancestors")) return false;
    if (!check(!doc.prepare_component({a},false,true,2,45),
               "Local rotation rejects a change to world-space physical dimensions")) return false;
    if (!check(doc.prepare_component({a},true,true,2,-90) && doc.commit(),
               "World rotation compatible with parent scaling is allowed")) return false;
    if (!check(doc.prepare_history(false) && doc.commit() && doc.can_redo() &&
               doc.prepare_component({a},false,false,2,0.75) && doc.commit() && !doc.can_redo(),
               "A fresh placement invalidates the redo branch")) return false;
    const auto singular=root/"singular.mvr";
    if (!archive(singular,fixture(a),{},"{1,0,0}{0,0,0}{0,0,1}{0,0,0}") || !doc.open(singular)) return false;
    if (!check(!doc.prepare_component({a},true,false,0,1.) && !doc.can_undo() && !doc.dirty(),
               "A singular ancestor rejects the transaction")) return false;
    const auto duplicate_layer=root/"duplicate-layer.mvr";
    if (!archive(duplicate_layer,fixture(a),{},"{1,0,0}{0,1,0}{0,0,1}{0,0,0}",
                 "<Layer uuid='33333333-3333-4333-8333-333333333333'/>") || !doc.open(duplicate_layer)) return false;
    if (!check(!doc.prepare_component({a},true,false,0,1.) &&
               doc.error().find("duplicated among scene layers")!=std::string::npos && !doc.dirty(),
               "An actually duplicated scene layer remains rejected with a specific diagnostic")) return false;
    const auto invalid=root/"invalid-placements.mvr";
    if (!archive(invalid,fixture(a)+fixture(a)+
        "<FocusPoint uuid='"+b+"'><Matrix>{1,0,0}{0,1,0}{0,0,1}{0,0,0}</Matrix></FocusPoint>") || !doc.open(invalid)) return false;
    return check(!doc.prepare_component({a},false,false,0,1.) && !doc.prepare_component({b},false,false,0,1.) &&
                 !doc.can_undo() && !doc.dirty(),"Ambiguous UUID and unpublished object type cannot be edited");
}

// Count authored definitions across types while leaving extension references outside the identity domain.
bool test_scene_projection(const std::filesystem::path &root) {
    const auto path=root/"scene-projection.mvr";
    const std::string truss="55555555-5555-4555-8555-555555555555";
    const std::string objects=fixture(a,"<FixtureID>F-10</FixtureID>")+fixture(b)+
        "<Truss uuid='"+truss+"' name='Geometry3D'><UserData><Data provider='Perastage'><TrussInfo uuid='"+truss+
        "'/><Fixture uuid='"+a+"'/></Data></UserData></Truss><Support uuid='"+b+"'/>"
        "<truss uuid='66666666-6666-4666-8666-666666666666'/>";
    MvrDocument doc;
    if (!archive(path,objects) || !doc.open(path)) return false;
    const auto rows=doc.scene_objects();
    if (!check(rows.size()==7 && rows[2]->type=="Fixture" && rows[2]->fixture_id=="F-10" &&
               rows[2]->parent_element==rows[1]->element,"Projection exposes authored identity, fixture ID and parent in source order")) return false;
    if (!check(rows[4]->name=="Geometry3D" && rows[4]->activation_identity &&
               doc.prepare({a},0,true),"References in vendor metadata preserve truss and fixture eligibility")) return false;
    return check(!rows[3]->activation_identity && !rows[5]->activation_identity &&
                 !rows[6]->activation_identity && !doc.object(b) && !doc.prepare({b},0,true),
                 "Real cross-type duplicates and legacy spellings remain read-only");
}

} // namespace
// Exercise exact no-op bytes, field-local edits, atomic commands, history and safe exports.
int main() {
    peraviz::runtime_storage::TemporaryWorkspace workspace("document-test");
    const auto root = workspace.path();
    if (!test_placement(root) || !test_placement_parents(root) || !test_scene_projection(root)) return 1;
    auto source = root / "source.mvr";
    if (!archive(source,
                 fixture(a) +
                     fixture(b, "<DMXInvertPan>false</DMXInvertPan><DMXInvertTilt>true</DMXInvertTilt>")))
        return 1;
    MvrDocument doc;
    if (!check(doc.open(source), doc.error().c_str()))
        return 1;
    auto initial = doc.xml();
    const auto original_bytes = bytes(source);
    {
        std::ofstream external(source, std::ios::binary | std::ios::trunc);
        external << "changed by another application";
    }
    if (!check(doc.export_mvr(root / "snapshot.mvr") && bytes(root / "snapshot.mvr") == original_bytes,
               "Immutable snapshot survives external source changes"))
        return 1;
    {
        std::ofstream restore(source, std::ios::binary | std::ios::trunc);
        restore << original_bytes;
    }

    if (!check(doc.prepare_local_atmosphere("{}", "{\"version\":1}") && doc.pending_local_atmosphere() &&
                   doc.commit() && !doc.dirty() && doc.xml() == initial &&
                   doc.prepare_history(false) && doc.pending_local_atmosphere() &&
                   doc.pending()[0].atmosphere_after == "{}" && doc.commit() &&
                   doc.prepare_history(true) && doc.pending()[0].atmosphere_before == "{}" &&
                   doc.commit() && doc.prepare_history(false) && doc.commit(),
               "Project atmosphere participates in the common history without touching XML"))
        return 1;
    if (!check(doc.prepare_local_atmosphere("{}", "A", 1) && doc.commit() &&
                   doc.prepare_local_atmosphere("A", "B", 1) && doc.commit() &&
                   doc.prepare_history(false) && doc.pending()[0].atmosphere_after == "{}" && doc.commit() &&
                   doc.prepare_history(true) && doc.pending()[0].atmosphere_after == "B" && doc.commit(),
               "Continuous atmosphere edits retain both gesture endpoints"))
        return 1;
    doc.mark_saved();
    if (!check(doc.prepare_local_atmosphere("B", "C", 1) && doc.commit() &&
                   doc.prepare_history(false) && doc.pending()[0].atmosphere_after == "B" && doc.commit() &&
                   doc.prepare_history(false) && doc.commit(), "Save splits atmosphere history"))
        return 1;
    if (!check(!doc.fixture(a)->current[0].present && !doc.fixture(a)->current[0].value,
               "Absent inversion remains distinct from explicit false"))
        return 1;
    if (!check(doc.export_mvr(root / "noop.mvr") && bytes(source) == bytes(root / "noop.mvr"),
               "No-op archive must be byte-identical"))
        return 1;
    if (!check(!doc.prepare({a, "synthetic"}, 0, true) && doc.xml() == initial && !doc.dirty(),
               "Invalid multi-edit is atomic"))
        return 1;
    if (!check(doc.prepare({a, b}, 0, true) && doc.commit() && doc.dirty(),
               "Multi-fixture command commits atomically"))
        return 1;
    auto expected = initial;
    auto at = expected.find("<DMXInvertPan>false</DMXInvertPan>");
    expected.replace(at, strlen("<DMXInvertPan>false</DMXInvertPan>"), "<DMXInvertPan>true</DMXInvertPan>");
    at = expected.find("</Fixture>");
    expected.insert(at, "<DMXInvertPan>true</DMXInvertPan>");
    if (!check(doc.xml() == expected, "Only intended XML field ranges may change"))
        return 1;
    if (!check(doc.export_mvr(root / "edited.mvr"), doc.error().c_str()))
        return 1;
    auto canonical = doc.canonical_archive();
    if (!check(bytes(canonical) == bytes(root / "edited.mvr"),
               "All callers consume the same canonical archive bytes"))
        return 1;
    MvrDocument reopened;
    if (!check(reopened.open(root / "edited.mvr") && reopened.fixture(a)->current[0].value,
               "Edited MVR reopens"))
        return 1;
    doc.mark_saved();
    if (!check(!doc.dirty() && doc.prepare_history(false) && doc.commit() && doc.xml() == initial &&
                   doc.dirty(),
               "Undo restores absence and exact source XML after a save point"))
        return 1;
    if (!check(doc.prepare_history(true) && doc.commit() && !doc.dirty(), "Redo restores saved semantics"))
        return 1;
    if (!check(!doc.export_mvr(source) && !doc.export_mvr(root / "edited.mvr") &&
                   bytes(source) == bytes(root / "noop.mvr"),
               "Source and existing outputs cannot be overwritten"))
        return 1;
    if (!check(!doc.export_mvr(root / "missing" / "bad.mvr") && doc.fixture(a)->current[0].value,
               "Failed write preserves editing state"))
        return 1;
    int number = 0;
    for (const auto &bad :
         {std::string("<DMXInvertPan>1</DMXInvertPan>"),
          std::string("<DMXInvertTilt>true</DMXInvertTilt><DMXInvertTilt>false</DMXInvertTilt>"),
          std::string("<DMXInvertPan><!--vendor-->true</DMXInvertPan>")}) {
        auto p = root / ("invalid-" + std::to_string(number++) + ".mvr");
        archive(p, fixture(a, bad));
        MvrDocument invalid;
        if (!check(invalid.open(p) && !invalid.prepare({a}, 0, true),
                   "Malformed, duplicate or marked-up declarations reject editing"))
            return 1;
    }
    auto duplicate = root / "duplicate.mvr";
    archive(duplicate, fixture(a) + fixture(a));
    MvrDocument ambiguous;
    if (!check(ambiguous.open(duplicate) && !ambiguous.prepare({a}, 1, true),
               "Duplicate UUIDs never match by assumption"))
        return 1;
    auto unsafe = root / "unsafe.mvr";
    archive(unsafe, fixture(a), "../escape");
    MvrDocument traversal;
    if (!check(!traversal.open(unsafe) && !traversal.export_mvr(root / "unsafe-out.mvr"),
               "Unsafe ZIP paths block mutation and export"))
        return 1;
    auto nested = root / "nested.mvr";
    auto parent = fixture(a);
    parent.insert(parent.find("</Fixture>"), "<ChildList>" + fixture(b) + "</ChildList>");
    archive(nested, parent);
    MvrDocument nested_doc;
    if (!check(nested_doc.open(nested) && nested_doc.prepare({a, b}, 1, true) && nested_doc.commit() &&
                   nested_doc.export_mvr(root / "nested-edited.mvr"),
               "Nested fixtures preserve parent-child identities under multi-edit"))
        return 1;
    int invalid_case = 0;
    for (const auto &body : {fixture("generated/fixture"), fixture(a, "<x:Other>&undeclared;</x:Other>"),
                             fixture(a, std::string(1, char(0xff)))}) {
        auto path = root / ("unsafe-xml-" + std::to_string(number++) + ".mvr");
        archive(path, body);
        MvrDocument invalid;
        const bool loaded = invalid.open(path);
        if (!check(invalid_case++ == 0 ? loaded && !invalid.prepare({"generated/fixture"}, 0, true) : !loaded,
                   "Invalid encoding, entities and synthetic identities cannot be edited"))
            return 1;
    }
    auto alias = root / "alias.mvr";
    archive(alias, fixture(a), "GENERALSCENEDESCRIPTION.XML");
    MvrDocument alias_doc;
    if (!check(!alias_doc.open(alias), "Case-aliased archive paths are rejected conservatively"))
        return 1;
    if (!check(!doc.export_mvr({}), "Empty output path reports a failure without exceptions"))
        return 1;
    auto legacy = root / "legacy.mvr";
    {
        peraviz::archive::ZipArchive zip;
        zip.open_create_or_modify(legacy);
        zip.write_file("GeneralSceneDescription.xml",
                       "<GeneralSceneDescription><Scene><Layers/></Scene></GeneralSceneDescription>");
        zip.close();
    }
    MvrDocument opaque;
    if (!check(!opaque.open(legacy) && !opaque.ready() && !opaque.canonical_archive().empty() &&
                   bytes(opaque.canonical_archive()) == bytes(legacy) &&
                   !opaque.export_mvr(root / "legacy-export.mvr"),
               "Legacy opaque PVZ copies preserve bytes without granting unsafe canonical editing/export"))
        return 1;
    auto bounded = root / "bounded.mvr";
    auto large_xml = initial;
    constexpr size_t xml_bound = 32 * 1024 * 1024;
    large_xml.insert(large_xml.find("<Scene>"),
                     "<!--" + std::string(xml_bound - 1 - large_xml.size() - 7, 'p') + "-->");
    {
        peraviz::archive::ZipArchive zip;
        if (!zip.open_create_or_modify(bounded) ||
            !zip.write_file("GeneralSceneDescription.xml", large_xml) || !zip.close())
            return 1;
    }
    MvrDocument bounded_doc;
    if (!check(bounded_doc.open(bounded) && !bounded_doc.prepare({a}, 0, true) &&
                   bounded_doc.pending().empty() && !bounded_doc.dirty() && !bounded_doc.can_undo(),
               "Oversized edits fail before a runtime transaction or history change"))
        return 1;
    auto oversized = root / "oversized.mvr";
    {
        peraviz::archive::ZipArchive zip;
        if (!zip.open_create_or_modify(oversized) ||
            !zip.write_file("GeneralSceneDescription.xml", large_xml + "  ") || !zip.close())
            return 1;
    }
    MvrDocument oversized_doc;
    if (!check(!oversized_doc.open(oversized) && bytes(oversized_doc.canonical_archive()) == bytes(oversized),
               "XML exceeding the editing bound remains an exact opaque PVZ source"))
        return 1;
    std::cout << "MVR document preservation tests passed\n";
}
