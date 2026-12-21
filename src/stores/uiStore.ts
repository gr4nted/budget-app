import { create } from 'zustand'

/** Purely visual state: whether the add/edit sheet is open, and which transaction it edits. */
interface UiStore {
    formOpen: boolean
    editingId: string | null
    openAdd: () => void
    openEdit: (id: string) => void
    closeForm: () => void
}

export const useUiStore = create<UiStore>()((set) => ({
    formOpen: false,
    editingId: null,
    openAdd: () => set({ formOpen: true, editingId: null }),
    openEdit: (id) => set({ formOpen: true, editingId: id }),
    closeForm: () => set({ formOpen: false, editingId: null }),
}))