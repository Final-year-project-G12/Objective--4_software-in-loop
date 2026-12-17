function d = twin_export_dir(regime)
%TWIN_EXPORT_DIR  Folder holding the Python export of one regime (Assam/export_r<k>).
here = fileparts(mfilename('fullpath'));
d = fullfile(here, '..', sprintf('export_r%d', regime));
end
