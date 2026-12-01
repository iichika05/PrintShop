window.psDownload = (filename, content) => {
    const blob = new Blob([content], { type: 'text/csv;charset=utf-8' });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = filename;
    document.body.appendChild(a);
    a.click();
    a.remove();
    setTimeout(() => URL.revokeObjectURL(url), 1000);
};

window.psDownloadStream = async (filename, streamRef) => {
    const buffer = await streamRef.arrayBuffer();
    const blob = new Blob([buffer], { type: 'application/octet-stream' });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = filename;
    document.body.appendChild(a);
    a.click();
    a.remove();
    setTimeout(() => URL.revokeObjectURL(url), 1000);
};

window.psPrint = () => window.print();
window.psBack = () => history.back();

// hide the floating pill while the on-screen keyboard is up
(() => {
    let t;
    const field = 'input:not([type=checkbox]):not([type=radio]):not([type=range]):not([type=color]):not([type=file]),textarea,select';
    addEventListener('focusin', e => {
        if (e.target && e.target.matches && e.target.matches(field)) {
            clearTimeout(t);
            document.body.classList.add('ps-kb');
        }
    });
    addEventListener('focusout', () => {
        t = setTimeout(() => document.body.classList.remove('ps-kb'), 150);
    });
})();